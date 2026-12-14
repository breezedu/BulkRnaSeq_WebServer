# 🧬 RNA-seq Web Pipeline

**STAR + fastqcut + Nextflow + MultiQC** — fully containerized with a web interface.

Upload FASTQs via the browser, run the pipeline, and download aligned BAMs, count matrices, TPM/FPKM tables, and MultiQC reports.

---

## Quick Start

### 1. Prepare Reference Files

Place your reference files in the `ref/` directory:

```
ref/
├── GRCh38.fa
└── gencode.v44.annotation.gtf
```

### 2. Build STAR Index (one-time, ~30-60 min)

```bash
docker compose run --rm star-index
```

This creates `ref/star_index/`. Only needs to be done once.

### 3. Start the Web App

```bash
docker compose up --build -d
```

Open **http://localhost:8000** in your browser.

### 4. Use the Web Interface

1. **Upload tab**: Drag & drop your `*_R1.fastq.gz` and `*_R2.fastq.gz` files
2. **Pipeline tab**: Configure batch size (default: 24) and click **Start Pipeline**
3. **Results tab**: Download BAMs, count matrices, TPM/FPKM tables, and MultiQC report

---

## Pipeline Steps

| Step | Tool | Output |
|------|------|--------|
| Adapter trimming | fastqcut | Trimmed FASTQs |
| Alignment | STAR (GRCh38) | Sorted BAM + BAI |
| Gene counts | STAR --quantMode GeneCounts | Per-sample count files |
| Merge counts | Python/pandas | `counts_matrix.tsv` |
| TPM/FPKM | Python/pandas | `tpm_matrix.tsv`, `fpkm_matrix.tsv` |
| Mapping summary | Python | `mapping_rate_summary.tsv` |
| QC report | MultiQC | `multiqc_report.html` |

---

## Output Files

```
data/output/
├── aligned/
│   ├── sample1.Aligned.sortedByCoord.out.bam
│   ├── sample1.Aligned.sortedByCoord.out.bam.bai
│   └── sample1.Log.final.out
├── trimmed/
│   ├── sample1_trimmed_R1.fastq.gz
│   └── sample1_trimmed_R2.fastq.gz
├── counts_matrix.tsv
├── tpm_matrix.tsv
├── fpkm_matrix.tsv
├── tpm_fpkm_combined.tsv
├── mapping_rate_summary.tsv
└── multiqc_report.html
```

---

## Input Requirements

Paired-end FASTQ files with naming convention:
```
sample1_R1.fastq.gz    sample1_R2.fastq.gz
sample2_R1.fastq.gz    sample2_R2.fastq.gz
```

---

## Batch Processing (96 Samples)

The pipeline processes **24 samples per batch** by default to prevent OOM errors. For 96 samples:

1. Upload all 96 sample pairs
2. Set batch size to 24 in the Pipeline config
3. Nextflow automatically queues jobs with `maxForks = 2` for STAR

**Resource recommendations:**

| RAM | Max Concurrent STAR | Config |
|-----|---------------------|--------|
| 32 GB | 2 | `maxForks = 2` |
| 64 GB | 3–4 | `maxForks = 3` |
| 128 GB | 6–8 | `maxForks = 6` |

Edit `pipeline/nextflow.config` to adjust.

---

## CLI Usage (without web UI)

You can also run the pipeline directly:

```bash
# Place FASTQs in data/input/, then:
docker compose run rnaseq \
  nextflow run /pipeline/main.nf \
    --input /data/input \
    --outdir /data/output \
    -resume
```

---

## Resume Failed Runs

Nextflow automatically caches completed steps. If a run fails:

```bash
# Via web UI: just click "Start Pipeline" again
# Via CLI:
nextflow run /pipeline/main.nf -resume
```

---

## Project Structure

```
rnaseq-pipeline/
├── backend/
│   └── app.py              # FastAPI web server
├── frontend/
│   └── index.html           # Web interface
├── pipeline/
│   ├── main.nf              # Nextflow workflow
│   ├── nextflow.config      # Resource configuration
│   └── scripts/
│       ├── merge_counts.py
│       ├── compute_tpm_fpkm.py
│       └── mapping_summary.py
├── ref/                     # Reference genome (you provide)
│   ├── GRCh38.fa
│   ├── gencode.v44.annotation.gtf
│   └── star_index/          # Built by star-index service
├── data/
│   ├── input/               # Upload FASTQs here
│   └── output/              # Pipeline results
├── docker-compose.yml
├── Dockerfile
├── entrypoint.sh
└── README.md
```

---

## Software Versions

- STAR 2.7.11b
- fastqcut (fastp-based)
- Nextflow (latest)
- MultiQC 1.19
- Python 3 + pandas
- Ubuntu 22.04 base

---

## Author

Jeff Du

## License

MIT License
