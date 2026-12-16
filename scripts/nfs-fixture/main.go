// Loopback-only NFS test server. This program is never linked into Kater.
package main

import (
	"context"
	"fmt"
	"log"
	"net"
	"os"
	"path/filepath"

	"github.com/go-git/go-billy/v5"
	"github.com/go-git/go-billy/v5/osfs"
	nfs "github.com/willscott/go-nfs"
	"github.com/willscott/go-nfs/helpers"
)

type readOnly struct{ billy.Filesystem }

func (readOnly) Capabilities() billy.Capability                        { return billy.ReadCapability | billy.SeekCapability }
func (readOnly) Create(string) (billy.File, error)                     { return nil, billy.ErrReadOnly }
func (readOnly) OpenFile(string, int, os.FileMode) (billy.File, error) { return nil, billy.ErrReadOnly }
func (readOnly) Remove(string) error                                   { return billy.ErrReadOnly }
func (readOnly) Rename(string, string) error                           { return billy.ErrReadOnly }
func (readOnly) MkdirAll(string, os.FileMode) error                    { return billy.ErrReadOnly }
func (readOnly) TempFile(string, string) (billy.File, error)           { return nil, billy.ErrReadOnly }
func (readOnly) Symlink(string, string) error                          { return billy.ErrReadOnly }
func (readOnly) Chroot(string) (billy.Filesystem, error)               { return nil, billy.ErrReadOnly }

func (r readOnly) Open(path string) (billy.File, error) {
	if filepath.Base(path) == "Restricted.txt" {
		return nil, os.ErrPermission
	}
	return r.Filesystem.Open(path)
}

type handler struct{ nfs.Handler }

func (h handler) Mount(ctx context.Context, c net.Conn, request nfs.MountRequest) (nfs.MountStatus, billy.Filesystem, []nfs.AuthFlavor) {
	status, fs, auth := h.Handler.Mount(ctx, c, request)
	switch string(request.Dirpath) {
	case "/Media":
		return status, fs, []nfs.AuthFlavor{nfs.AuthFlavorUnix}
	case "/Anonymous":
		return status, fs, auth
	default:
		return nfs.MountStatusErrAcces, fs, nil
	}
}

func main() {
	if len(os.Args) != 3 {
		log.Fatal("Usage: nfs-fixture <temporary test library> <port or 0>")
	}
	dir := os.Args[1]
	if _, err := os.Stat(filepath.Join(dir, ".kater-fixture")); err != nil {
		log.Fatal("Expected a temporary test library")
	}
	listener, err := net.Listen("tcp4", "127.0.0.1:"+os.Args[2])
	if err != nil {
		log.Fatal(err)
	}
	fs := &readOnly{osfs.New(dir, osfs.WithBoundOS())}
	wrapper := handler{helpers.NewNullAuthHandler(fs)}
	fmt.Println(listener.Addr().(*net.TCPAddr).Port)
	log.Fatal(nfs.Serve(listener, helpers.NewCachingHandler(wrapper, 4096)))
}
