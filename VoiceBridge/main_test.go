package main

import (
	"bytes"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"io"
	"net"
	"testing"
	"time"
)

type fake struct {
	frames chan []byte
	done   chan struct{}
}

func (f fake) close() { close(f.done) }
func (f fake) transfer(b []byte, rx bool) error {
	if rx {
		select {
		case v := <-f.frames:
			copy(b, v)
		case <-f.done:
			return io.EOF
		}
	} else {
		for i := range b {
			b[i] ^= 0x55
		}
		f.frames <- bytes.Clone(b)
	}
	return nil
}
func TestTunnel(t *testing.T) {
	for _, mode := range []string{"test", "voice", "reject", "denied"} {
		t.Run(mode, func(t *testing.T) {
			cert, pin := identity()
			pub, priv, _ := ed25519.GenerateKey(rand.Reader)
			a, b := net.Pipe()
			done := make(chan struct{})
			go func() {
				defer close(done)
				serve(tls.Server(a, &tls.Config{Certificates: []tls.Certificate{cert}}), pub, mode != "test", func(rate int) (device, byte) {
					if mode == "denied" {
						return nil, 4
					}
					if rate == 16000 {
						return nil, 5
					}
					return fake{make(chan []byte, 1), make(chan struct{})}, 8
				})
			}()
			c := tls.Client(b, &tls.Config{InsecureSkipVerify: true, VerifyConnection: func(s tls.ConnectionState) error {
				if sha256.Sum256(s.PeerCertificates[0].Raw) != pin {
					return io.EOF
				}
				return nil
			}})
			defer b.Close()
			c.SetDeadline(time.Now().Add(4 * time.Second))
			challenge := make([]byte, 32)
			if _, e := io.ReadFull(c, challenge); e != nil {
				t.Fatal(e)
			}
			if mode == "reject" {
				challenge[0] ^= 1
			}
			c.Write(ed25519.Sign(priv, challenge))
			status := make([]byte, 1)
			_, e := io.ReadFull(c, status)
			if mode == "reject" {
				if e == nil {
					t.Fatal("accepted")
				}
				return
			}
			if e != nil {
				t.Fatal(e)
			}
			if mode == "denied" {
				if status[0] != 4 {
					t.Fatal("report")
				}
				return
			}
			if mode == "voice" && status[0] != 8 {
				t.Fatal("fallback")
			}
			for i := 0; i < 50; i++ {
				sent := make([]byte, int(status[0])*40)
				rand.Read(sent)
				if _, e := c.Write(sent); e != nil {
					t.Fatal(e)
				}
				got := make([]byte, len(sent))
				if _, e := io.ReadFull(c, got); e != nil {
					t.Fatal(e)
				}
				if mode == "voice" {
					for j := range sent {
						sent[j] ^= 0x55
					}
				}
				if !bytes.Equal(sent, got) {
					t.Fatal("data")
				}
			}
			b.Close()
			select {
			case <-done:
			case <-time.After(time.Second):
				t.Fatal("stalled")
			}
		})
	}
}
