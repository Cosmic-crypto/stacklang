#!/usr/bin/env bash
set -euo pipefail

echo "Building stacklang for all platforms via the build system..."
echo "This uses Zig's build graph for automatic parallelism and caching."

# Run the cross-compilation build step defined in build.zig.
# The build system compiles all targets in parallel and caches results.
zig build release-all

echo "All builds completed! Binaries are in: zig-out/bin/"
ls -lh zig-out/bin/
