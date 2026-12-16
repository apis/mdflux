package main

import (
	"archive/zip"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
)

const downloadBaseURL = "https://storage.googleapis.com/chrome-for-testing-public"

func main() {
	if len(os.Args) < 3 {
		fmt.Fprintf(os.Stderr, "Usage: %s <chrome-version> <dest-dir>\n", os.Args[0])
		os.Exit(1)
	}
	version := os.Args[1]
	destRoot := os.Args[2]

	platform, err := cftPlatform(runtime.GOOS, runtime.GOARCH)
	if err != nil {
		fmt.Fprintf(os.Stderr, "%v\n", err)
		os.Exit(1)
	}

	versionDir := filepath.Join(destRoot, version)
	execPath, err := filepath.Abs(filepath.Join(versionDir, executableRelPath(platform)))
	if err != nil {
		fmt.Fprintf(os.Stderr, "filepath.Abs() failed: %v\n", err)
		os.Exit(1)
	}

	if _, err := os.Stat(execPath); err == nil {
		fmt.Fprintf(os.Stderr, "Chrome for Testing v%s (%s) already present\n", version, platform)
		fmt.Println(execPath)
		return
	}

	url := fmt.Sprintf("%s/%s/%s/chrome-%s.zip", downloadBaseURL, version, platform, platform)
	fmt.Fprintf(os.Stderr, "Downloading Chrome for Testing v%s (%s)...\n", version, platform)

	if err := os.MkdirAll(destRoot, 0755); err != nil {
		fmt.Fprintf(os.Stderr, "os.MkdirAll() failed: %v\n", err)
		os.Exit(1)
	}

	zipPath, err := download(url, destRoot)
	if err != nil {
		fmt.Fprintf(os.Stderr, "Download failed: %v\n", err)
		os.Exit(1)
	}
	defer os.Remove(zipPath)

	tmpDir := versionDir + ".tmp"
	if err := os.RemoveAll(tmpDir); err != nil {
		fmt.Fprintf(os.Stderr, "os.RemoveAll() failed: %v\n", err)
		os.Exit(1)
	}

	fmt.Fprintf(os.Stderr, "Extracting to %s...\n", versionDir)
	if err := unzip(zipPath, tmpDir); err != nil {
		os.RemoveAll(tmpDir)
		fmt.Fprintf(os.Stderr, "Extraction failed: %v\n", err)
		os.Exit(1)
	}

	if err := os.RemoveAll(versionDir); err != nil {
		fmt.Fprintf(os.Stderr, "os.RemoveAll() failed: %v\n", err)
		os.Exit(1)
	}
	if err := os.Rename(tmpDir, versionDir); err != nil {
		fmt.Fprintf(os.Stderr, "os.Rename() failed: %v\n", err)
		os.Exit(1)
	}

	if _, err := os.Stat(execPath); err != nil {
		fmt.Fprintf(os.Stderr, "Chrome executable not found after extraction: %v\n", err)
		os.Exit(1)
	}

	fmt.Fprintf(os.Stderr, "Chrome for Testing v%s ready\n", version)
	fmt.Println(execPath)
}

func cftPlatform(goos, goarch string) (string, error) {
	switch {
	case goos == "linux" && goarch == "amd64":
		return "linux64", nil
	case goos == "windows" && goarch == "amd64":
		return "win64", nil
	case goos == "windows" && goarch == "386":
		return "win32", nil
	case goos == "darwin" && goarch == "arm64":
		return "mac-arm64", nil
	case goos == "darwin" && goarch == "amd64":
		return "mac-x64", nil
	}
	return "", fmt.Errorf("Chrome for Testing is not available for %s/%s", goos, goarch)
}

func executableRelPath(platform string) string {
	dir := "chrome-" + platform
	switch {
	case strings.HasPrefix(platform, "win"):
		return filepath.Join(dir, "chrome.exe")
	case strings.HasPrefix(platform, "mac"):
		return filepath.Join(dir, "Google Chrome for Testing.app", "Contents", "MacOS", "Google Chrome for Testing")
	default:
		return filepath.Join(dir, "chrome")
	}
}

func download(url, dir string) (string, error) {
	resp, err := http.Get(url)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("HTTP %d for %s", resp.StatusCode, url)
	}

	f, err := os.CreateTemp(dir, "chrome-*.zip")
	if err != nil {
		return "", err
	}
	defer f.Close()

	if _, err := io.Copy(f, resp.Body); err != nil {
		os.Remove(f.Name())
		return "", err
	}
	return f.Name(), nil
}

func unzip(zipPath, dest string) error {
	r, err := zip.OpenReader(zipPath)
	if err != nil {
		return err
	}
	defer r.Close()

	absDest, err := filepath.Abs(dest)
	if err != nil {
		return err
	}

	for _, f := range r.File {
		target := filepath.Join(absDest, filepath.FromSlash(f.Name))
		if target != absDest && !strings.HasPrefix(target, absDest+string(os.PathSeparator)) {
			return fmt.Errorf("invalid path in archive: %s", f.Name)
		}

		mode := f.Mode()
		switch {
		case mode.IsDir():
			if err := os.MkdirAll(target, 0755); err != nil {
				return err
			}
		case mode&os.ModeSymlink != 0:
			if err := extractSymlink(f, target); err != nil {
				return err
			}
		default:
			if err := extractFile(f, target, mode.Perm()); err != nil {
				return err
			}
		}
	}
	return nil
}

func extractSymlink(f *zip.File, target string) error {
	rc, err := f.Open()
	if err != nil {
		return err
	}
	defer rc.Close()

	link, err := io.ReadAll(rc)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(target), 0755); err != nil {
		return err
	}
	return os.Symlink(string(link), target)
}

func extractFile(f *zip.File, target string, perm os.FileMode) error {
	if err := os.MkdirAll(filepath.Dir(target), 0755); err != nil {
		return err
	}
	if perm == 0 {
		perm = 0644
	}

	rc, err := f.Open()
	if err != nil {
		return err
	}
	defer rc.Close()

	out, err := os.OpenFile(target, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, perm)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, rc); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}
