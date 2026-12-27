#pragma once
int PawOpen(const char *host, const char *user, const char *password, const char *fingerprint);
void PawClose(int connection);
int PawFrame(int connection, void **frame);
int PawKey(int connection, int key);
