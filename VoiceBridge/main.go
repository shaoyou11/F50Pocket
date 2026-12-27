package main

import (
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/hex"
	"fmt"
	"io"
	"math/big"
	"net"
	"os"
	"time"
)

type device interface {
	transfer([]byte, bool) error
	close()
}

func identity() (tls.Certificate, [32]byte) {
	k, e := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if e != nil {
		panic(e)
	}
	t := &x509.Certificate{SerialNumber: big.NewInt(1), NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(24 * time.Hour), KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}}
	der, e := x509.CreateCertificate(rand.Reader, t, t, &k.PublicKey, k)
	if e != nil {
		panic(e)
	}
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: k}, sha256.Sum256(der)
}
func serve(c net.Conn, key ed25519.PublicKey, live bool, open func(int) (device, byte)) {
	defer c.Close()
	c.SetDeadline(time.Now().Add(6 * time.Second))
	challenge := make([]byte, 32)
	rand.Read(challenge)
	if _, e := c.Write(challenge); e != nil {
		return
	}
	sig := make([]byte, 64)
	if _, e := io.ReadFull(c, sig); e != nil || !ed25519.Verify(key, challenge, sig) {
		return
	}
	if !live {
		if _, e := c.Write([]byte{16}); e != nil {
			return
		}
		frame := make([]byte, 640)
		for i := 0; i < 50; i++ {
			if _, e := io.ReadFull(c, frame); e != nil {
				return
			}
			if _, e := c.Write(frame); e != nil {
				return
			}
		}
		return
	}
	var dev device
	var status byte
	for _, rate := range []int{16000, 8000} {
		dev, status = open(rate)
		if dev != nil {
			break
		}
	}
	if dev == nil {
		c.Write([]byte{status})
		return
	}
	defer dev.close()
	if _, e := c.Write([]byte{status}); e != nil {
		return
	}
	done := make(chan struct{})
	defer close(done)
	go func() {
		down := make([]byte, int(status)*40)
		for {
			select {
			case <-done:
				return
			default:
			}
			if dev.transfer(down, true) != nil {
				c.Close()
				return
			}
			c.SetWriteDeadline(time.Now().Add(2 * time.Second))
			if _, e := c.Write(down); e != nil {
				c.Close()
				return
			}
		}
	}()
	up := make([]byte, int(status)*40)
	for {
		c.SetReadDeadline(time.Now().Add(2 * time.Second))
		if _, e := io.ReadFull(c, up); e != nil {
			return
		}
		if dev.transfer(up, false) != nil {
			return
		}
	}
}
func main() {
	if len(os.Args) != 4 {
		return
	}
	ip := net.ParseIP(os.Args[1])
	if !ip.IsPrivate() || ip.To4() == nil {
		return
	}
	pub, e := hex.DecodeString(os.Args[2])
	if e != nil || len(pub) != 32 {
		return
	}
	mode := os.Args[3]
	if mode != "test" && mode != "voice" {
		return
	}
	listener, e := net.ListenTCP("tcp4", &net.TCPAddr{IP: ip})
	if e != nil {
		return
	}
	defer listener.Close()
	cert, pin := identity()
	fmt.Printf("%d %x\n", listener.Addr().(*net.TCPAddr).Port, pin)
	listener.SetDeadline(time.Now().Add(12 * time.Second))
	conn, e := listener.AcceptTCP()
	if e != nil {
		return
	}
	listener.Close()
	// A stalled driver must not leave a capture stream running after loss of peer.
	time.AfterFunc(2*time.Hour, func() { os.Exit(0) })
	serve(tls.Server(conn, &tls.Config{Certificates: []tls.Certificate{cert}, MinVersion: tls.VersionTLS13}), pub, mode == "voice", openDevice)
}
