#!/bin/bash
set -e

echo "════════════════════════════════════════"
echo "  RNA-seq Pipeline Server"
echo "  STAR + fastqcut + Nextflow + MultiQC"
echo "════════════════════════════════════════"
echo ""
echo "  Web UI:  http://localhost:8800"
echo "  API:     http://localhost:8800/api"
echo ""
echo "  Ref dir: /ref"
echo "  Input:   /data/input"
echo "  Output:  /data/output"
echo ""

# Verify STAR index exists
if [ -d "/ref/star_index" ] && [ -f "/ref/star_index/Genome" ]; then
    echo "  ✓ STAR index found"
else
    echo "  ⚠ STAR index not found at /ref/star_index"
    echo "    Build it first with:"
    echo "    docker compose --profile tools run star-index"
fi

echo ""
echo "════════════════════════════════════════"
echo ""

# Ensure data directories exist
mkdir -p /data/input /data/output /data/meta

# Start FastAPI backend
cd /app/backend
exec python3 -m uvicorn app:app \
    --host 0.0.0.0 \
    --port 8800 \
    --workers 1 \
    --log-level info
