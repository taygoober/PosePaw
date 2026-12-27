package main

import (
	"context"
	"errors"
	"net/netip"
	"sync"
	"time"

	"github.com/knallli/alpha2go/ptpip"
)

// One latest-frame slot, independent of the control channel. Old frames
// are dropped even if the display is slow or the camera is in burst mode.
type session struct {
	ctx        context.Context
	cancel     context.CancelFunc
	mu         sync.Mutex
	client     *ptpip.Client
	jpeg       []byte
	failure    int
	keys       sync.Mutex
	half, full bool
}

func newSession() *session {
	ctx, cancel := context.WithCancel(context.Background())
	return &session{ctx: ctx, cancel: cancel}
}

func (s *session) fail(code int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.failure = code
	s.client = nil
	s.jpeg = nil
}

func (s *session) take() ([]byte, int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	frame := s.jpeg
	s.jpeg = nil
	return frame, s.failure
}

func (s *session) connect(address, user, password, fingerprint string) {
	ip, err := netip.ParseAddr(address)
	if err != nil || !ip.Is4() || !(ip.IsPrivate() || ip.IsLinkLocalUnicast()) {
		s.fail(-1)
		return
	}
	dialer := ptpip.NewSSHDialer(ptpip.SSHConfig{User: user, Password: password, Fingerprint: fingerprint})
	defer dialer.Close()
	s.run(address, ptpip.Options{Name: "PosePaw", DialContext: dialer.DialContext, IOTimeout: 4 * time.Second})
}

func (s *session) run(address string, options ptpip.Options) {
	// Limit initial setup without putting a deadline on an active JPEG stream.
	timer := time.AfterFunc(22*time.Second, s.cancel)
	defer timer.Stop()
	defer s.cancel()
	c, err := ptpip.Dial(s.ctx, address, options)
	if err != nil {
		var mismatch *ptpip.FingerprintMismatchError
		switch {
		case errors.As(err, &mismatch):
			s.fail(-2)
		case errors.Is(err, ptpip.ErrSSHAuth):
			s.fail(-3)
		default:
			s.fail(-4)
		}
		return
	}
	defer c.Close()
	di, err := c.GetDeviceInfo(s.ctx)
	if err != nil || !di.IsSony() || c.OpenSession(s.ctx, 1) != nil {
		s.fail(-5)
		return
	}
	if _, err = c.SonyHandshake(s.ctx); err != nil {
		s.fail(-5)
		return
	}
	// PosePaw never consumes captured files. Insist on camera-only storage,
	// without silently changing the photographer's settings.
	props, err := c.SonyGetProps(s.ctx, false)
	if err != nil {
		s.fail(-6)
		return
	}
	card := false
	for _, p := range props {
		if p.Code == ptpip.SonyPropStoreDestination {
			card = p.Current.Int == ptpip.SonyStoreCard
		}
	}
	if !card {
		s.fail(-7)
		return
	}
	live, err := c.SonyOpenLiveView(s.ctx)
	if err != nil {
		s.fail(-8)
		return
	}
	defer live.Close()
	defer s.release(c)
	go func() {
		select {
		case <-c.Done():
			s.cancel()
		case <-s.ctx.Done():
		}
	}()
	for {
		f, err := live.Next()
		if err != nil || s.ctx.Err() != nil {
			s.fail(-9)
			return
		}
		if len(f.JPEG) < 4 || f.JPEG[0] != 0xff || f.JPEG[1] != 0xd8 {
			continue
		}
		timer.Stop()
		s.mu.Lock()
		s.client = c
		s.jpeg = f.JPEG
		s.mu.Unlock()
	}
}

func (s *session) send(key int) bool {
	s.keys.Lock()
	defer s.keys.Unlock()
	s.mu.Lock()
	c := s.client
	s.mu.Unlock()
	if c == nil || s.ctx.Err() != nil {
		return false
	}
	ctx, cancel := context.WithTimeout(s.ctx, 2500*time.Millisecond)
	defer cancel()
	var held *bool
	var code uint16
	switch key {
	case 6, 7:
		held, code = &s.half, ptpip.SonyCtlShutterHalf
	case 8, 9:
		held, code = &s.full, ptpip.SonyCtlShutterFull
	default:
		return false
	}
	down := key == 7 || key == 9
	if down {
		*held = true
	}
	if c.SonyButton(ctx, code, down) != nil {
		return false
	}
	*held = down
	return true
}

// The video channel can end while the control channel is still usable.
// Always try both releases before closing the camera session.
func (s *session) release(c *ptpip.Client) {
	s.keys.Lock()
	defer s.keys.Unlock()
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	if s.full {
		_ = c.SonyButton(ctx, ptpip.SonyCtlShutterFull, false)
	}
	if s.half {
		_ = c.SonyButton(ctx, ptpip.SonyCtlShutterHalf, false)
	}
}

func main() {}
