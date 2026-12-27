package main

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/jpeg"
	"net/http"
	"net/http/httptest"
	"slices"
	"testing"
	"time"

	"github.com/knallli/alpha2go/ptpip"
	"github.com/knallli/alpha2go/ptpip/ptpiptest"
)

func TestPreviewWhileShooting(t *testing.T) {
	var photo bytes.Buffer
	if err := jpeg.Encode(&photo, image.NewRGBA(image.Rect(0, 0, 24, 16)), nil); err != nil {
		t.Fatal(err)
	}
	stream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		header := make([]byte, 16)
		binary.LittleEndian.PutUint32(header, 16)
		binary.LittleEndian.PutUint32(header[4:], uint32(photo.Len()))
		for {
			if _, err := w.Write(header); err != nil {
				return
			}
			if _, err := w.Write(photo.Bytes()); err != nil {
				return
			}
			w.(http.Flusher).Flush()
			select {
			case <-r.Context().Done():
				return
			case <-time.After(time.Millisecond * 20):
			}
		}
	}))
	defer stream.Close()
	cam, err := ptpiptest.Start(ptpiptest.Options{Dir: t.TempDir(), Sony: true, Props: []ptpip.SonyProp{
		{Code: ptpip.SonyPropStoreDestination, Type: 4, Current: ptpip.SonyValue{Int: ptpip.SonyStoreCard}},
		{Code: ptpip.SonyPropLiveViewURL, Type: 0xffff, Current: ptpip.SonyValue{Str: stream.URL + "/liveviewstream"}},
	}})
	if err != nil {
		t.Fatal(err)
	}
	defer cam.Close()
	s := newSession()
	defer s.cancel()
	done := make(chan struct{})
	go func() { defer close(done); s.run(cam.Addr(), ptpip.Options{}) }()
	frame := func() {
		t.Helper()
		until := time.Now().Add(4 * time.Second)
		for time.Now().Before(until) {
			data, status := s.take()
			if status != 0 {
				t.Fatal(status)
			}
			if len(data) > 0 {
				if !bytes.Equal(data, photo.Bytes()) {
					t.Fatal("wrong JPEG")
				}
				return
			}
			time.Sleep(time.Millisecond * 10)
		}
		t.Fatal("no new frame")
	}
	frame()
	for _, key := range []int{7, 9, 8, 6} {
		if !s.send(key) {
			t.Fatalf("key %d", key)
		}
		frame()
	}
	want := []ptpiptest.ControlCall{{Code: 0xd2c1, Value: 2}, {Code: 0xd2c2, Value: 2}, {Code: 0xd2c2, Value: 1}, {Code: 0xd2c1, Value: 1}}
	if !slices.Equal(cam.Controls(), want) {
		t.Fatal(cam.Controls())
	}
	if !s.send(7) || !s.send(9) {
		t.Fatal("second press")
	}
	s.cancel()
	select {
	case <-done:
	case <-time.After(4 * time.Second):
		t.Fatal("disconnect")
	}
	if !slices.Equal(cam.Controls(), append(want, want...)) {
		t.Fatal("missing emergency release", cam.Controls())
	}
	if frame, status := s.take(); frame != nil || status != -9 || s.send(7) {
		t.Fatal("stale frame or control after disconnect")
	}
}

func TestRefuseHostOnly(t *testing.T) {
	cam, err := ptpiptest.Start(ptpiptest.Options{Dir: t.TempDir(), Sony: true, Props: []ptpip.SonyProp{
		{Code: ptpip.SonyPropStoreDestination, Type: 4, Current: ptpip.SonyValue{Int: ptpip.SonyStoreHost}},
	}})
	if err != nil {
		t.Fatal(err)
	}
	defer cam.Close()
	s := newSession()
	s.run(cam.Addr(), ptpip.Options{})
	if _, code := s.take(); code != -7 || s.send(9) || len(cam.Controls()) != 0 {
		t.Fatal(code)
	}
}
