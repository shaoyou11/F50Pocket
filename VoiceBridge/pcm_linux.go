// Linux arm64 ALSA UAPI, interleaved signed 16-bit mono, no mixer changes.
package main

import (
	"bytes"
	"os"
	"runtime"
	"syscall"
	"time"
	"unsafe"
)

type hw struct {
	flags                                  uint32
	masks                                  [8][8]uint32
	intervals                              [21][3]uint32
	request, changed, info, bits, num, den uint32
	fifo                                   uint64
	reserved                               [64]byte
}
type sw struct {
	mode, step, sleep                                  uint32
	avail, align, start, stop, silence, size, boundary uint64
	reserved                                           [64]byte
}
type xfer struct {
	result int64
	data   *byte
	frames uint64
}
type pair [2]int

func (p pair) close() {
	for _, fd := range p {
		if fd >= 0 {
			syscall.Close(fd)
		}
	}
}
func ctl(fd int, op uintptr, arg unsafe.Pointer) error {
	_, _, e := syscall.Syscall(syscall.SYS_IOCTL, uintptr(fd), op, uintptr(arg))
	if e != 0 {
		return e
	}
	return nil
}
func configure(fd, rate int) error {
	var h hw
	h.request = 0xffffffff
	h.masks[0][0] = 1 << 3 // RW_INTERLEAVED
	h.masks[1][0] = 1 << 2 // S16_LE
	h.masks[2][0] = 1
	for i := 0; i < 12; i++ {
		h.intervals[i][1] = 0xffffffff
	}
	for index, val := range map[int]int{0: 16, 1: 16, 2: 1, 3: rate, 5: rate / 50, 7: 4} {
		h.intervals[index] = [3]uint32{uint32(val), uint32(val), 4}
	}
	if e := ctl(fd, 0xc2604111, unsafe.Pointer(&h)); e != nil {
		return e
	}
	period := uint64(rate / 50)
	s := sw{step: 1, avail: period, align: 1, start: period, stop: 4 * period, boundary: 4 * period}
	for s.boundary <= ((1<<63-1)-s.stop)/2 {
		s.boundary *= 2
	}
	if e := ctl(fd, 0xc0884113, unsafe.Pointer(&s)); e != nil {
		return e
	}
	return ctl(fd, 0x4140, nil)
}
func openDevice(rate int) (device, byte) {
	pcm, e := os.ReadFile("/proc/asound/pcm")
	if e != nil || !bytes.Contains(pcm, []byte("00-09: FE_ST_VOICE_C ")) || !bytes.Contains(pcm, []byte("00-18: FE_ST_VOICE_PCM_P ")) {
		return nil, 1
	}
	p := pair{-1, -1}
	for i, path := range []string{"/dev/snd/pcmC0D9c", "/dev/snd/pcmC0D18p"} {
		fd, err := syscall.Open(path, syscall.O_RDWR|syscall.O_NONBLOCK|syscall.O_CLOEXEC, 0)
		if err != nil {
			p.close()
			return nil, byte(2 + i)
		}
		p[i] = fd
		if configure(fd, rate) != nil {
			p.close()
			return nil, byte(4 + i)
		}
	}
	return p, byte(rate / 1000)
}
func (p pair) transfer(data []byte, capture bool) error {
	fd, op := p[1], uintptr(0x40184150)
	if capture {
		fd, op = p[0], 0x80184151
	}
	end := time.Now().Add(1500 * time.Millisecond)
	for len(data) > 0 {
		if time.Now().After(end) {
			return syscall.ETIMEDOUT
		}
		x := xfer{data: &data[0], frames: uint64(len(data) / 2)}
		e := ctl(fd, op, unsafe.Pointer(&x))
		runtime.KeepAlive(data)
		if e == nil && x.result < 0 {
			e = syscall.Errno(-x.result)
		}
		if e == syscall.EAGAIN || e == syscall.EINTR {
			time.Sleep(time.Millisecond)
			continue
		}
		if e == syscall.EPIPE {
			if e = ctl(fd, 0x4140, nil); e == nil {
				continue
			}
		}
		if e != nil {
			return e
		}
		if x.result <= 0 || uint64(x.result) > x.frames {
			return syscall.EIO
		}
		data = data[2*x.result:]
	}
	return nil
}
