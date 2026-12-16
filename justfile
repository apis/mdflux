# Set shell for Windows compatibility
[windows]
set shell := ["powershell.exe", "-NoLogo", "-Command"]

# Platform-specific executable suffix
exe_suffix := if os() == "windows" { ".exe" } else { "" }

default: build

# Build the mdflux binary
build:
    @echo "Building mdflux..."
    @go build -o bin/mdflux{{exe_suffix}} ./cmd/mdflux
    @echo "Build complete: bin/mdflux{{exe_suffix}}"

# Build production binary (stripped, no debug info, no paths)
release: clean fetch-assets
    @echo "Building production mdflux..."
    @go build -trimpath -ldflags="-s -w" -o bin/mdflux{{exe_suffix}} ./cmd/mdflux
    @echo "Production build complete: bin/mdflux{{exe_suffix}}"

# Clean build artifacts
[unix]
clean:
    @echo "Cleaning..."
    @rm -rf bin/
    @go clean
    @echo "Clean complete"

[windows]
clean:
    @echo "Cleaning..."
    @if (Test-Path bin) { Remove-Item -Recurse -Force bin }
    @go clean
    @echo "Clean complete"

# Run tests
test:
    @echo "Running tests..."
    @go test -v ./...

# Run tests with coverage
coverage:
    @echo "Running tests with coverage..."
    @go test -coverprofile=coverage.out ./...
    @go tool cover -func=coverage.out
    @echo "Coverage report: coverage.out"

# Run tests with coverage and open HTML report
coverage-html: coverage
    @echo "Generating HTML coverage report..."
    @go tool cover -html=coverage.out -o coverage.html
    @echo "HTML report: coverage.html"

# Download and verify dependencies
deps:
    @echo "Downloading dependencies..."
    @go mod download
    @go mod verify
    @go mod tidy
    @echo "Dependencies ready"

# Format code
fmt:
    @echo "Formatting code..."
    @go fmt ./...
    @echo "Format complete"

# Mermaid.js version to download
mermaid_version := "12.4.1"
mermaid_url := "https://cdn.jsdelivr.net/npm/mermaid@" + mermaid_version + "/dist/mermaid.min.js"
mermaid_dest := "web/assets/mermaid.min.js"

# Fetch mermaid.min.js from CDN
[unix]
fetch-mermaid:
    @echo "Fetching mermaid.js v{{mermaid_version}}..."
    @mkdir -p $(dirname {{mermaid_dest}})
    @curl -sL {{mermaid_url}} -o {{mermaid_dest}}
    @echo "Downloaded to {{mermaid_dest}} ($(wc -c < {{mermaid_dest}} | tr -d ' ') bytes)"

[windows]
fetch-mermaid:
    @echo "Fetching mermaid.js v{{mermaid_version}}..."
    @New-Item -ItemType Directory -Force -Path (Split-Path {{mermaid_dest}}) | Out-Null
    @Invoke-WebRequest -Uri {{mermaid_url}} -OutFile {{mermaid_dest}}
    @echo "Downloaded to {{mermaid_dest}}"

# KaTeX version to download
katex_version := "0.19.1"
katex_dest := "web/assets/katex.min.css"

# Fetch KaTeX CSS with embedded fonts (fully offline)
[unix]
fetch-katex:
    @echo "Building katex-embed tool..."
    @go build -o bin/katex-embed{{exe_suffix}} ./tools/katex-embed
    @mkdir -p $(dirname {{katex_dest}})
    @./bin/katex-embed{{exe_suffix}} {{katex_dest}} {{katex_version}}

[windows]
fetch-katex:
    @echo "Building katex-embed tool..."
    @go build -o bin/katex-embed{{exe_suffix}} ./tools/katex-embed
    @New-Item -ItemType Directory -Force -Path (Split-Path {{katex_dest}}) | Out-Null
    @.\bin\katex-embed{{exe_suffix}} {{katex_dest}} {{katex_version}}

# Fetch all external assets
fetch-assets: fetch-mermaid fetch-katex

# Full rebuild: clean, fetch all assets, and build
rebuild: clean fetch-assets build

# Update demo: convert demo.md to HTML and PDF
demo: build
    @echo "Converting demo.md to HTML..."
    @./bin/mdflux{{exe_suffix}} -i docs/demo.md -o docs/demo.html -f html
    @echo "Converting demo.md to PDF..."
    @./bin/mdflux{{exe_suffix}} -i docs/demo.md -o docs/demo.pdf -f pdf
    @echo "Demo updated: docs/demo.html, docs/demo.pdf"

# Chrome for Testing version used by chrome-test (see https://googlechromelabs.github.io/chrome-for-testing/)
chrome_version := "159.0.8154.107"
chrome_dir := ".chrome"
chrome_test_out := "bin/chrome-test"

# Download pinned Chrome for Testing into .chrome/<version>/
fetch-chrome:
    @go build -o bin/chrome-fetch{{exe_suffix}} ./tools/chrome-fetch
    @{{ if os() == "windows" { ".\\bin\\chrome-fetch" } else { "./bin/chrome-fetch" } }}{{exe_suffix}} {{chrome_version}} {{chrome_dir}}

# Convert docs/demo.md and test/*.md to HTML and PDF using the pinned Chrome for Testing
[unix]
chrome-test: build
    #!/usr/bin/env bash
    set -euo pipefail
    go build -o bin/chrome-fetch ./tools/chrome-fetch
    chrome="$(./bin/chrome-fetch {{chrome_version}} {{chrome_dir}})"
    echo "Using $("$chrome" --version)"
    export MDFLUX_PDF_CHROME_MODE=manual MDFLUX_PDF_CHROME_PATH="$chrome"
    mkdir -p {{chrome_test_out}}
    for f in docs/demo.md test/*.md; do
        name="$(basename "$f" .md)"
        echo "Converting $f..."
        ./bin/mdflux -l warn -i "$f" -o "{{chrome_test_out}}/$name.html" -f html
        ./bin/mdflux -l warn -i "$f" -o "{{chrome_test_out}}/$name.pdf" -f pdf
    done
    echo "Output: {{chrome_test_out}}/"

[windows]
chrome-test: build
    @go build -o bin/chrome-fetch.exe ./tools/chrome-fetch
    @$chrome = (.\bin\chrome-fetch.exe {{chrome_version}} {{chrome_dir}}); if ($LASTEXITCODE -ne 0) { exit 1 }; $env:MDFLUX_PDF_CHROME_MODE = 'manual'; $env:MDFLUX_PDF_CHROME_PATH = $chrome; New-Item -ItemType Directory -Force -Path {{chrome_test_out}} | Out-Null; Get-ChildItem docs/demo.md, test/*.md | ForEach-Object { Write-Host "Converting $($_.FullName)..."; .\bin\mdflux.exe -l warn -i $_.FullName -o "{{chrome_test_out}}/$($_.BaseName).html" -f html; if ($LASTEXITCODE -ne 0) { exit 1 }; .\bin\mdflux.exe -l warn -i $_.FullName -o "{{chrome_test_out}}/$($_.BaseName).pdf" -f pdf; if ($LASTEXITCODE -ne 0) { exit 1 } }; Write-Host "Output: {{chrome_test_out}}/"
