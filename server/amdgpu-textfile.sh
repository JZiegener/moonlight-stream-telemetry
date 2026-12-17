#!/usr/bin/env bash
# amdgpu-textfile.sh
# Reads AMD GPU metrics from sysfs/hwmon and writes Prometheus textfile format.
# Run by amdgpu-textfile.timer every 15 seconds.
set -euo pipefail

TEXTFILE_DIR="/var/lib/node_exporter/textfile_collector"
OUTFILE="${TEXTFILE_DIR}/amdgpu.prom"
TMPFILE="${TEXTFILE_DIR}/amdgpu.prom.tmp"

# Discover AMD GPU — find first card with vendor 0x1002
GPU=""
for card in /sys/class/drm/card*/device; do
    [[ -r "$card/vendor" ]] || continue
    if [[ "$(cat "$card/vendor")" == "0x1002" ]]; then
        GPU="$card"
        break
    fi
done
[[ -z "$GPU" ]] && { echo "# no AMD GPU found at $(date -Iseconds)" > "$OUTFILE"; exit 0; }

CARD_NAME=$(basename "$(dirname "$GPU")")

# Discover hwmon for this GPU
HWMON=""
for h in "$GPU"/hwmon/hwmon*; do
    if [[ -r "$h/name" && "$(cat "$h/name")" == "amdgpu" ]]; then
        HWMON="$h"
        break
    fi
done
[[ -z "$HWMON" ]] && { echo "# no amdgpu hwmon found at $(date -Iseconds)" > "$OUTFILE"; exit 0; }

# Helper: read a sysfs file, return 0 if missing
read_sysfs() { [[ -r "$1" ]] && cat "$1" || echo 0; }

# Read raw values
UTIL=$(read_sysfs "$GPU/gpu_busy_percent")
VRAM_USED=$(read_sysfs "$GPU/mem_info_vram_used")
VRAM_TOTAL=$(read_sysfs "$GPU/mem_info_vram_total")
TEMP_EDGE_MILLI=$(read_sysfs "$HWMON/temp1_input")
TEMP_JUNC_MILLI=$(read_sysfs "$HWMON/temp2_input")
POWER_MICRO=$(read_sysfs "$HWMON/power1_average")

# Convert units: millidegrees → degrees, microwatts → watts
# Use awk for floating point — bash can't do decimal arithmetic
TEMP_EDGE=$(awk "BEGIN {printf \"%.1f\", ${TEMP_EDGE_MILLI} / 1000}")
TEMP_JUNC=$(awk "BEGIN {printf \"%.1f\", ${TEMP_JUNC_MILLI} / 1000}")
POWER=$(awk "BEGIN {printf \"%.2f\", ${POWER_MICRO} / 1000000}")

# Write Prometheus textfile format
cat > "$TMPFILE" << PROM
# HELP amdgpu_util_percent GPU compute utilization percentage
# TYPE amdgpu_util_percent gauge
amdgpu_util_percent{gpu="${CARD_NAME}"} ${UTIL}
# HELP amdgpu_vram_used_bytes VRAM currently allocated in bytes
# TYPE amdgpu_vram_used_bytes gauge
amdgpu_vram_used_bytes{gpu="${CARD_NAME}"} ${VRAM_USED}
# HELP amdgpu_vram_total_bytes Total VRAM in bytes
# TYPE amdgpu_vram_total_bytes gauge
amdgpu_vram_total_bytes{gpu="${CARD_NAME}"} ${VRAM_TOTAL}
# HELP amdgpu_temp_celsius GPU temperature in Celsius
# TYPE amdgpu_temp_celsius gauge
amdgpu_temp_celsius{gpu="${CARD_NAME}",sensor="edge"} ${TEMP_EDGE}
amdgpu_temp_celsius{gpu="${CARD_NAME}",sensor="junction"} ${TEMP_JUNC}
# HELP amdgpu_power_watts Average GPU package power draw in watts
# TYPE amdgpu_power_watts gauge
amdgpu_power_watts{gpu="${CARD_NAME}"} ${POWER}
PROM

# Atomic rename so node_exporter never reads a partial file
mv "$TMPFILE" "$OUTFILE"
