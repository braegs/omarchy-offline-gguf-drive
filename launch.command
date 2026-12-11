#!/bin/bash
# Double-click on macOS (Finder) to start the offline model server.
cd "$(dirname "$0")" && exec bash ./launch.sh "$@"
