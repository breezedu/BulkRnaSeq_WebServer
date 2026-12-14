# ═══════════════════════════════════════════
# RNA-seq Pipeline Container — v28
# Modular pipeline: fastp + FastQC + STAR + Salmon + HTSeq-count + MultiQC
#                 + RSeQC (infer_experiment, read_distribution)
# Nextflow retained but no longer required for modular workflow
# ═══════════════════════════════════════════

FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV PATH="/usr/local/bin:${PATH}"

# ── System dependencies ──
RUN apt-get update && apt-get install -y \
    wget curl unzip gzip \
    build-essential \
    python3 python3-pip \
    samtools \
    openjdk-17-jre-headless \
    perl \
    && rm -rf /var/lib/apt/lists/*

ENV JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64

# ── STAR aligner (2.7.11b) ──
RUN wget -q https://github.com/alexdobin/STAR/archive/2.7.11b.tar.gz \
    && tar -xzf 2.7.11b.tar.gz \
    && cp STAR-2.7.11b/bin/Linux_x86_64_static/STAR /usr/local/bin/ \
    && rm -rf 2.7.11b.tar.gz STAR-2.7.11b

# ── Salmon (1.9.0) ──
# Salmon ships bundled .so libs including its own libz. Copying them to
# /usr/local/lib clobbers the system libz and breaks Java/FastQC font
# rendering (ZLIB_1.2.9 conflict). Instead, keep Salmon's libs isolated
# in /opt/salmon/lib and inject LD_LIBRARY_PATH only for the salmon process
# via a thin wrapper script — system libz stays untouched.
RUN wget -q https://github.com/COMBINE-lab/salmon/releases/download/v1.9.0/salmon-1.9.0_linux_x86_64.tar.gz \
    && tar -xzf salmon-1.9.0_linux_x86_64.tar.gz \
    && mkdir -p /opt/salmon/lib \
    && cp salmon-1.9.0_linux_x86_64/bin/salmon /opt/salmon/salmon \
    && cp salmon-1.9.0_linux_x86_64/lib/*.so* /opt/salmon/lib/ \
    && rm -rf salmon-1.9.0_linux_x86_64.tar.gz salmon-1.9.0_linux_x86_64 \
    && printf '#!/bin/sh\nexport LD_LIBRARY_PATH=/opt/salmon/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}\nexec /opt/salmon/salmon "$@"\n' \
       > /usr/local/bin/salmon \
    && chmod +x /usr/local/bin/salmon

# ── fastp (adapter trimmer) ──
RUN wget -q http://opengene.org/fastp/fastp \
    && chmod +x fastp \
    && mv fastp /usr/local/bin/fastp

# ── FastQC ──
RUN wget -q https://www.bioinformatics.babraham.ac.uk/projects/fastqc/fastqc_v0.12.1.zip \
    && unzip -q fastqc_v0.12.1.zip \
    && chmod +x FastQC/fastqc \
    && mv FastQC /opt/fastqc \
    && ln -s /opt/fastqc/fastqc /usr/local/bin/fastqc \
    && rm fastqc_v0.12.1.zip

# ── Nextflow (kept for compatibility — not used by modular workflow) ──
RUN curl -s https://get.nextflow.io | bash \
    && mv nextflow /usr/local/bin/ \
    && chmod +x /usr/local/bin/nextflow

# ── UCSC tools: gtfToGenePred + genePredToBed ──
# Required by RSeQC to build BED12 gene model from GENCODE GTF (one-time, cached to /ref)
RUN wget -q http://hgdownload.soe.ucsc.edu/admin/exe/linux.x86_64/gtfToGenePred \
    && wget -q http://hgdownload.soe.ucsc.edu/admin/exe/linux.x86_64/genePredToBed \
    && chmod +x gtfToGenePred genePredToBed \
    && mv gtfToGenePred genePredToBed /usr/local/bin/

# ── Python: MultiQC + data science stack ──
RUN pip3 install --no-cache-dir \
    multiqc==1.19 \
    pandas==2.1.4 \
    numpy==1.26.2

# ── HTSeq-count (gene-level counting from BAMs) ──
RUN pip3 install --no-cache-dir \
    pysam \
    "HTSeq>=2.0"

# ── RSeQC (infer_experiment + read_distribution for Alignment QC tab) ──
RUN pip3 install --no-cache-dir \
    RSeQC==5.0.3

# ── FastAPI backend ──
RUN pip3 install --no-cache-dir \
    fastapi==0.104.1 \
    uvicorn==0.24.0 \
    python-multipart==0.0.6 \
    pydantic==2.5.2 \
    "cryptography>=42.0" 

# ── Directory structure ──
RUN mkdir -p /data/input /data/output /ref /pipeline /app/frontend

# ── Copy pipeline files ──
COPY pipeline/ /pipeline/
COPY backend/ /app/backend/
COPY frontend/ /app/frontend/

WORKDIR /pipeline

# ── Entrypoint ──
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh && sed -i 's/\r$//' /entrypoint.sh

EXPOSE 8800

ENTRYPOINT ["/entrypoint.sh"]
