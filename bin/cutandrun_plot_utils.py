#!/usr/bin/env python3
"""Shared domain models, parsers, and publication-grade matplotlib helpers for CUT&RUN QC plots."""

from __future__ import annotations

import csv
import math
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Sequence

import matplotlib
import matplotlib.pyplot as plt
import numpy as np

# Use non-interactive Agg backend for headless container execution
matplotlib.use("Agg")

# Colorblind-safe Okabe-Ito inspired palette
PALETTE_HEX: list[str] = [
    "#0072B2",  # Blue
    "#D55E00",  # Vermilion / Orange-Red
    "#009E73",  # Bluish Green
    "#CC79A7",  # Reddish Purple
    "#E69F00",  # Orange / Gold
    "#56B4E9",  # Sky Blue
    "#F0E442",  # Yellow
    "#332288",  # Indigo
]

FEATURE_ORDER: list[str] = [
    "Promoter-TSS",
    "5' UTR",
    "Exon",
    "Intron",
    "3' UTR",
    "TTS",
    "Non-coding",
    "Intergenic",
    "Other / Unannotated",
]

FEATURE_COLORS: dict[str, str] = {
    "Promoter-TSS": "#0072B2",
    "5' UTR": "#56B4E9",
    "Exon": "#009E73",
    "Intron": "#E69F00",
    "3' UTR": "#F0E442",
    "TTS": "#CC79A7",
    "Non-coding": "#882255",
    "Intergenic": "#D55E00",
    "Other / Unannotated": "#999999",
}


@dataclass(frozen=True)
class SampleMetadata:
    """Metadata record parsed from samplesheet.csv."""

    sample_id: str
    sample_name: str
    condition: str
    target: str
    replicate: int
    peak_mode: str | None = None
    control_id: str | None = None


@dataclass
class HomerAnnotatedPeakRow:
    """Single row from HOMER annotatePeaks.pl output."""

    peak_id: str
    chrom: str
    start: int
    end: int
    strand: str
    annotation_raw: str
    annotation_category: str
    distance_to_tss: int | None
    gene_name: str
    gene_description: str
    gene_type: str
    tag_counts: list[float] = field(default_factory=list)

    @property
    def width_bp(self) -> int:
        return max(abs(self.end - self.start), 1)

    @property
    def width_kb(self) -> float:
        return self.width_bp / 1000.0


@dataclass
class HomerAnnotatedTable:
    """Parsed representation of a HOMER annotatePeaks.pl table."""

    target: str
    sample_ids: list[str]
    sample_names: list[str]
    sample_conditions: list[str]
    rows: list[HomerAnnotatedPeakRow]

    @property
    def num_peaks(self) -> int:
        return len(self.rows)

    @property
    def num_samples(self) -> int:
        return len(self.sample_ids)

    def tag_matrix(self) -> np.ndarray:
        """Return (N_peaks, N_samples) matrix of normalized tag counts."""
        if not self.rows or not self.sample_ids:
            return np.zeros((0, len(self.sample_ids)), dtype=np.float64)
        return np.array([row.tag_counts for row in self.rows], dtype=np.float64)

    def tags_per_kb_matrix(self) -> np.ndarray:
        """Return (N_peaks, N_samples) matrix of length-normalized tags per kb."""
        mat = self.tag_matrix()
        if mat.size == 0:
            return mat
        widths_kb = np.array([row.width_kb for row in self.rows], dtype=np.float64)[:, np.newaxis]
        return mat / widths_kb

    def widths_bp(self) -> np.ndarray:
        """Return 1D array of peak widths in base pairs."""
        return np.array([row.width_bp for row in self.rows], dtype=np.int64)


@dataclass
class DifferentialPeakRow:
    """Single row from HOMER getDifferentialPeaksReplicates.pl -all output."""

    peak_id: str
    chrom: str
    start: int
    end: int
    annotation_category: str
    distance_to_tss: int | None
    gene_name: str
    gene_description: str
    bg_tag_count: float
    treat_tag_count: float
    log2_fc: float
    p_value: float
    fdr: float

    @property
    def mean_log2_signal(self) -> float:
        """Return A = 0.5 * (log2(treat + 1) + log2(bg + 1)) for MA plotting."""
        return 0.5 * (math.log2(max(self.treat_tag_count, 0.0) + 1.0) + math.log2(max(self.bg_tag_count, 0.0) + 1.0))

    @property
    def display_label(self) -> str:
        """Return clean gene name or fallback coordinate/PeakID for plot callouts."""
        cleaned = self.gene_name.strip()
        if cleaned and cleaned not in {"-", "NA", ""}:
            return cleaned
        return f"{self.chrom}:{self.start}"


def configure_matplotlib_style() -> None:
    """Configure publication-quality matplotlib defaults."""
    plt.rcParams.update(
        {
            "font.family": "sans-serif",
            "font.sans-serif": ["DejaVu Sans", "Arial", "Helvetica"],
            "font.size": 10,
            "axes.titlesize": 12,
            "axes.titleweight": "bold",
            "axes.labelsize": 10,
            "axes.labelweight": "bold",
            "axes.edgecolor": "#333333",
            "axes.linewidth": 0.9,
            "xtick.labelsize": 9,
            "ytick.labelsize": 9,
            "legend.fontsize": 9,
            "figure.titlesize": 14,
            "figure.titleweight": "bold",
            "svg.fonttype": "none",
            "savefig.bbox": "tight",
            "savefig.pad_inches": 0.15,
        }
    )


def despine_axis(ax: plt.Axes, top: bool = True, right: bool = True) -> None:
    """Remove top and right spines for a clean modern appearance."""
    if top:
        ax.spines["top"].set_visible(False)
    if right:
        ax.spines["right"].set_visible(False)


def save_dual_figure(fig: plt.Figure, out_base: Path, dpi: int = 300) -> tuple[Path, Path]:
    """Save figure as both editable vector SVG and high-resolution PNG."""
    out_base.parent.mkdir(parents=True, exist_ok=True)
    svg_path = out_base.with_suffix(".svg")
    png_path = out_base.with_suffix(".png")
    fig.savefig(svg_path, format="svg")
    fig.savefig(png_path, format="png", dpi=dpi)
    plt.close(fig)
    return svg_path, png_path


def load_samplesheet(samplesheet_path: Path | None) -> dict[str, SampleMetadata]:
    """Parse and validate samplesheet.csv into a dictionary keyed by sample_id."""
    if samplesheet_path is None or not samplesheet_path.exists():
        raise FileNotFoundError(f"Samplesheet file does not exist: {samplesheet_path}")

    required_headers = ("sample_id", "sample_name", "condition", "target", "peak_mode", "replicate")
    required_cols = ("sample_id", "sample_name", "condition", "target", "replicate")
    records: dict[str, SampleMetadata] = {}
    target_to_peak_mode: dict[str, str] = {}
    with samplesheet_path.open("r", encoding="utf-8-sig") as handle:
        reader = csv.DictReader(handle)
        if not reader.fieldnames:
            raise ValueError(f"Samplesheet is empty or missing header row: {samplesheet_path}")
        header_set = {col.strip() for col in reader.fieldnames if col}
        missing_headers = [col for col in required_headers if col not in header_set]
        if missing_headers:
            raise ValueError(
                f"Samplesheet {samplesheet_path} is missing required column header(s): {', '.join(missing_headers)}"
            )

        for row_idx, row in enumerate(reader, start=2):
            cleaned = {k.strip(): (v or "").strip() for k, v in row.items() if k}
            if not any(cleaned.values()):
                continue

            target = cleaned.get("target", "")
            is_igg = target.lower() == "igg"
            missing_fields = [col for col in required_cols if not cleaned.get(col)]
            if not is_igg and not cleaned.get("peak_mode"):
                missing_fields.append("peak_mode")
            if missing_fields:
                raise ValueError(
                    f"Samplesheet {samplesheet_path} [Line {row_idx}]: missing required field(s): "
                    f"{', '.join(missing_fields)}"
                )

            sample_id = cleaned["sample_id"]
            sample_name = cleaned["sample_name"]
            condition = cleaned["condition"]
            peak_mode_raw = cleaned.get("peak_mode", "")
            peak_mode = peak_mode_raw.lower() if peak_mode_raw else None
            rep_str = cleaned["replicate"]

            if target.lower() == "default" or condition.lower() == "default":
                raise ValueError(
                    f"Samplesheet {samplesheet_path} [Line {row_idx}]: 'default' is not allowed for target or condition"
                )

            if not is_igg:
                if peak_mode not in {"narrow", "broad"}:
                    raise ValueError(
                        f"Samplesheet {samplesheet_path} [Line {row_idx}]: invalid peak_mode '{peak_mode_raw}' "
                        f"for sample_id '{sample_id}' (must be 'narrow' or 'broad')"
                    )
                prev_mode = target_to_peak_mode.get(target)
                if prev_mode is not None and prev_mode != peak_mode:
                    raise ValueError(
                        f"Samplesheet {samplesheet_path} [Line {row_idx}]: target '{target}' has conflicting "
                        f"peak_mode values ('{prev_mode}' vs '{peak_mode}')"
                    )
                target_to_peak_mode[target] = peak_mode
            else:
                peak_mode = None

            try:
                replicate = int(rep_str)
            except ValueError as exc:
                raise ValueError(
                    f"Samplesheet {samplesheet_path} [Line {row_idx}]: invalid replicate '{rep_str}' "
                    f"for sample_id '{sample_id}' (must be a positive integer)"
                ) from exc
            if replicate < 1:
                raise ValueError(
                    f"Samplesheet {samplesheet_path} [Line {row_idx}]: replicate must be >= 1 for sample_id '{sample_id}'"
                )

            if sample_id in records:
                raise ValueError(
                    f"Samplesheet {samplesheet_path} [Line {row_idx}]: duplicate sample_id '{sample_id}'"
                )

            control_id = cleaned.get("control_id") or None
            records[sample_id] = SampleMetadata(
                sample_id=sample_id,
                sample_name=sample_name,
                condition=condition,
                target=target,
                replicate=replicate,
                peak_mode=peak_mode,
                control_id=control_id,
            )

    if not records:
        raise ValueError(f"Samplesheet contains no valid sample rows: {samplesheet_path}")
    return records


def normalize_homer_annotation(raw_annotation: str) -> str:
    """Normalize raw HOMER Annotation strings into canonical genomic categories."""
    cleaned = raw_annotation.strip()
    if not cleaned or cleaned == "NA":
        return "Other / Unannotated"
    prefix = cleaned.split(" (")[0].split(".")[0].strip()
    lower = prefix.lower()
    if lower.startswith("promoter-tss") or lower.startswith("promoter"):
        return "Promoter-TSS"
    if lower.startswith("5' utr") or lower.startswith("5'-utr"):
        return "5' UTR"
    if lower.startswith("3' utr") or lower.startswith("3'-utr"):
        return "3' UTR"
    if lower.startswith("exon") or lower.startswith("coding"):
        return "Exon"
    if lower.startswith("intron"):
        return "Intron"
    if lower.startswith("tts"):
        return "TTS"
    if lower.startswith("non-coding") or lower.startswith("ncrna"):
        return "Non-coding"
    if lower.startswith("intergenic"):
        return "Intergenic"
    return "Other / Unannotated"


def extract_sample_id_from_tag_header(column_header: str) -> str:
    """Extract sample_id from a HOMER Tag Count column header."""
    # Example header:
    # "L9254-0001-0001_S141_L004 Tag Count in given bp (21443251.0 Total, ...)"
    # or "/path/to/L9254-0001-0001_S141_L004 Tag Count..."
    token = column_header.split(" Tag Count")[0].strip()
    token = Path(token).name
    if token.endswith("_tagdir"):
        token = token[: -len("_tagdir")]
    return token


def _build_homer_header_index(headers: Sequence[str]) -> dict[str, int]:
    """Map canonical lowercase HOMER column names to their 0-based column index."""
    index: dict[str, int] = {}
    for idx, raw in enumerate(headers):
        norm = raw.strip().lower()
        if idx == 0 and (norm.startswith("peakid") or norm.startswith("#peakid") or norm.startswith("#cmd=")):
            index["peak_id"] = idx
            continue
        if norm == "chr":
            index["chr"] = idx
        elif norm == "start":
            index["start"] = idx
        elif norm == "end":
            index["end"] = idx
        elif norm == "strand":
            index["strand"] = idx
        elif norm == "annotation":
            index["annotation"] = idx
        elif norm == "distance to tss":
            index["distance_to_tss"] = idx
        elif norm == "gene name":
            index["gene_name"] = idx
        elif norm == "gene description":
            index["gene_description"] = idx
        elif norm == "gene type":
            index["gene_type"] = idx
    return index


def _find_homer_diff_stat_columns(headers: Sequence[str]) -> tuple[int, int, int]:
    """Locate (log2_fc_idx, p_val_idx, fdr_idx) by header name in a HOMER differential table."""
    log2_fc_idx: int | None = None
    p_val_idx: int | None = None
    fdr_idx: int | None = None

    for idx, raw in enumerate(headers):
        norm = raw.strip().lower()
        if "log2 fold change" in norm or norm == "log2fc":
            log2_fc_idx = idx
        elif "adj. p-value" in norm or "adj p-value" in norm or "padj" in norm or norm == "fdr":
            fdr_idx = idx
        elif norm.endswith("p-value") or norm == "pvalue":
            p_val_idx = idx

    missing = []
    if log2_fc_idx is None:
        missing.append("Log2 Fold Change")
    if p_val_idx is None:
        missing.append("p-value")
    if fdr_idx is None:
        missing.append("adj. p-value")
    if missing:
        raise ValueError(
            f"HOMER differential table is missing required statistical header column(s): {', '.join(missing)}. "
            f"Headers found: {list(headers)}"
        )

    return log2_fc_idx, p_val_idx, fdr_idx


def _field(fields: Sequence[str], idx: int | None, default: str = "") -> str:
    if idx is None or idx >= len(fields):
        return default
    return fields[idx]


def parse_homer_annotated_table(
    table_path: Path,
    samplesheet_map: dict[str, SampleMetadata],
    target_override: str | None = None,
) -> HomerAnnotatedTable:
    """Parse a HOMER annotatePeaks.pl output table by header name into a HomerAnnotatedTable."""
    target_name = target_override or re.sub(r"_annotated_peaks\.txt$", "", table_path.name)

    with table_path.open("r", encoding="utf-8") as handle:
        header_line = ""
        for line in handle:
            if line.startswith("#") and not line.startswith("#PeakID"):
                continue
            header_line = line.rstrip("\r\n")
            break

        if not header_line:
            return HomerAnnotatedTable(
                target=target_name,
                sample_ids=[],
                sample_names=[],
                sample_conditions=[],
                rows=[],
            )

        headers = header_line.split("\t")
        col = _build_homer_header_index(headers)
        for req_key in ("chr", "start", "end"):
            if req_key not in col:
                raise ValueError(
                    f"HOMER annotated table '{table_path.name}' is missing required '{req_key}' column. "
                    f"Headers found: {headers}"
                )

        peak_id_idx = col.get("peak_id", 0)
        chr_idx = col["chr"]
        start_idx = col["start"]
        end_idx = col["end"]
        strand_idx = col.get("strand")
        ann_idx = col.get("annotation")
        dist_idx = col.get("distance_to_tss")
        gene_idx = col.get("gene_name")
        desc_idx = col.get("gene_description")
        type_idx = col.get("gene_type")

        tag_col_indices: list[int] = []
        sample_ids: list[str] = []
        sample_names: list[str] = []
        sample_conditions: list[str] = []

        for idx, col_name in enumerate(headers):
            if "tag count" not in col_name.lower():
                continue
            sid = extract_sample_id_from_tag_header(col_name)
            tag_col_indices.append(idx)
            sample_ids.append(sid)
            if sid not in samplesheet_map:
                raise ValueError(
                    f"Sample ID '{sid}' in annotated table '{table_path.name}' not found in samplesheet.csv. "
                    f"Available sample_ids: {', '.join(sorted(samplesheet_map))}"
                )
            meta = samplesheet_map[sid]
            sample_names.append(meta.sample_name)
            sample_conditions.append(meta.condition)

        min_required_idx = max(chr_idx, start_idx, end_idx)
        rows: list[HomerAnnotatedPeakRow] = []
        for line in handle:
            if not line.strip() or line.startswith("#"):
                continue
            fields = line.rstrip("\r\n").split("\t")
            if len(fields) <= min_required_idx:
                continue
            try:
                start = int(fields[start_idx])
                end = int(fields[end_idx])
            except ValueError:
                continue

            dist_tss: int | None = None
            raw_dist = _field(fields, dist_idx)
            if raw_dist:
                try:
                    dist_tss = int(float(raw_dist))
                except ValueError:
                    dist_tss = None

            raw_ann = _field(fields, ann_idx, "NA") or "NA"
            ann_cat = normalize_homer_annotation(raw_ann)
            gene_name = _field(fields, gene_idx).strip()
            gene_desc = _field(fields, desc_idx).strip()
            gene_type = _field(fields, type_idx).strip()

            tag_vals: list[float] = []
            for col_idx in tag_col_indices:
                if col_idx < len(fields):
                    try:
                        tag_vals.append(float(fields[col_idx]))
                    except ValueError:
                        tag_vals.append(0.0)
                else:
                    tag_vals.append(0.0)

            rows.append(
                HomerAnnotatedPeakRow(
                    peak_id=_field(fields, peak_id_idx),
                    chrom=fields[chr_idx],
                    start=start,
                    end=end,
                    strand=_field(fields, strand_idx, "+"),
                    annotation_raw=raw_ann,
                    annotation_category=ann_cat,
                    distance_to_tss=dist_tss,
                    gene_name=gene_name,
                    gene_description=gene_desc,
                    gene_type=gene_type,
                    tag_counts=tag_vals,
                )
            )

    return HomerAnnotatedTable(
        target=target_name,
        sample_ids=sample_ids,
        sample_names=sample_names,
        sample_conditions=sample_conditions,
        rows=rows,
    )


def parse_homer_differential_table(
    diff_path: Path,
    samplesheet_map: dict[str, SampleMetadata] | None = None,
    treatment: str | None = None,
    background: str | None = None,
) -> list[DifferentialPeakRow]:
    """Parse HOMER getDifferentialPeaksReplicates.pl -all output table by header name."""
    rows: list[DifferentialPeakRow] = []
    with diff_path.open("r", encoding="utf-8") as handle:
        header_fields: list[str] = []
        for line in handle:
            stripped = line.rstrip("\r\n")
            if not stripped:
                continue
            if stripped.startswith("#cmd=") or stripped.startswith("PeakID") or stripped.startswith("#PeakID"):
                header_fields = stripped.split("\t")
                break
            if stripped.startswith("#"):
                continue
            header_fields = stripped.split("\t")
            break

        if not header_fields:
            return rows

        col = _build_homer_header_index(header_fields)
        for req_key in ("chr", "start", "end"):
            if req_key not in col:
                raise ValueError(
                    f"HOMER differential table '{diff_path.name}' is missing required '{req_key}' column. "
                    f"Headers found: {header_fields}"
                )

        log2_fc_idx, p_val_idx, fdr_idx = _find_homer_diff_stat_columns(header_fields)

        peak_id_idx = col.get("peak_id", 0)
        chr_idx = col["chr"]
        start_idx = col["start"]
        end_idx = col["end"]
        ann_idx = col.get("annotation")
        dist_idx = col.get("distance_to_tss")
        gene_idx = col.get("gene_name")
        desc_idx = col.get("gene_description")

        # Identify tag-count columns by header name and group by samplesheet condition when available
        all_tag_col_indices = [
            idx for idx, h in enumerate(header_fields) if "tag count" in h.lower()
        ]
        bg_col_indices: list[int] = []
        treat_col_indices: list[int] = []

        if samplesheet_map and (treatment or background):
            for idx in all_tag_col_indices:
                sid = extract_sample_id_from_tag_header(header_fields[idx])
                meta = samplesheet_map.get(sid)
                if meta is None:
                    continue
                if treatment and meta.condition == treatment:
                    treat_col_indices.append(idx)
                elif background and meta.condition == background:
                    bg_col_indices.append(idx)

        # Fallback only if caller did not supply samplesheet/condition labels
        if not bg_col_indices and not treat_col_indices and len(all_tag_col_indices) >= 2:
            half = len(all_tag_col_indices) // 2
            bg_col_indices = all_tag_col_indices[:half]
            treat_col_indices = all_tag_col_indices[half:]

        min_required_idx = max(chr_idx, start_idx, end_idx, log2_fc_idx, p_val_idx, fdr_idx)

        for line in handle:
            stripped = line.rstrip("\r\n")
            if not stripped or stripped.startswith("#"):
                continue
            fields = stripped.split("\t")
            if len(fields) <= min_required_idx:
                continue
            try:
                start = int(fields[start_idx])
                end = int(fields[end_idx])
                log2_fc = float(fields[log2_fc_idx])
                p_val = float(fields[p_val_idx])
                fdr_val = float(fields[fdr_idx])
            except ValueError:
                continue

            dist_tss: int | None = None
            raw_dist = _field(fields, dist_idx)
            if raw_dist:
                try:
                    dist_tss = int(float(raw_dist))
                except ValueError:
                    dist_tss = None

            raw_ann = _field(fields, ann_idx, "NA") or "NA"
            ann_cat = normalize_homer_annotation(raw_ann)
            gene_name = _field(fields, gene_idx).strip()
            gene_desc = _field(fields, desc_idx).strip()

            bg_vals: list[float] = []
            for idx in bg_col_indices:
                if idx < len(fields):
                    try:
                        bg_vals.append(float(fields[idx]))
                    except ValueError:
                        continue
            treat_vals: list[float] = []
            for idx in treat_col_indices:
                if idx < len(fields):
                    try:
                        treat_vals.append(float(fields[idx]))
                    except ValueError:
                        continue

            bg_val = sum(bg_vals) / len(bg_vals) if bg_vals else 0.0
            treat_val = sum(treat_vals) / len(treat_vals) if treat_vals else 0.0

            rows.append(
                DifferentialPeakRow(
                    peak_id=_field(fields, peak_id_idx),
                    chrom=fields[chr_idx],
                    start=start,
                    end=end,
                    annotation_category=ann_cat,
                    distance_to_tss=dist_tss,
                    gene_name=gene_name,
                    gene_description=gene_desc,
                    bg_tag_count=bg_val,
                    treat_tag_count=treat_val,
                    log2_fc=log2_fc,
                    p_value=max(p_val, 1e-300),
                    fdr=max(fdr_val, 1e-300),
                )
            )
    return rows


def count_bed_intervals(bed_path: Path) -> int:
    """Count non-empty, non-comment, non-header lines in a BED/narrowPeak/broadPeak file."""
    if not bed_path.exists():
        return 0
    count = 0
    with bed_path.open("r", encoding="utf-8", errors="replace") as handle:
        for line in handle:
            stripped = line.strip()
            if not stripped or stripped.startswith("#") or stripped.startswith("track") or stripped.startswith("browser"):
                continue
            count += 1
    return count


IGG_COLOR_HEX: str = "#7F7F7F"


def is_igg_label(label: str) -> bool:
    """Return True if a condition, target, or sample label represents an IgG negative control."""
    tokens = [tok for tok in re.split(r"[^a-z0-9]+", label.strip().lower()) if tok]
    return "igg" in tokens


def build_condition_color_map(conditions: Sequence[str]) -> dict[str, str]:
    """Assign deterministic colorblind-safe hex colors to unique conditions (neutral gray for IgG)."""
    unique_conds: list[str] = []
    for cond in conditions:
        if cond not in unique_conds:
            unique_conds.append(cond)
    color_map: dict[str, str] = {}
    palette_idx = 0
    for cond in unique_conds:
        if is_igg_label(cond):
            color_map[cond] = IGG_COLOR_HEX
        else:
            color_map[cond] = PALETTE_HEX[palette_idx % len(PALETTE_HEX)]
            palette_idx += 1
    return color_map

