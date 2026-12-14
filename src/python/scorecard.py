"""Small, self-contained renderer for Monitor joint-score exports."""

from __future__ import annotations

import csv
import os
from pathlib import Path

import matplotlib

matplotlib.use("Agg")

import matplotlib.pyplot as plt
import matplotlib.patheffects as patheffects
import numpy as np
from matplotlib.colors import SymLogNorm
from matplotlib.lines import Line2D

SIGNIFICANT_REFERENCE_BETTER = "#ff1a1a"  # red
SIGNIFICANT_COMPARISON_BETTER = "#1a5cff"  # blue
NOT_SIGNIFICANT_EDGE = "#777777"


def _write_scorecard_outputs(rows: list[dict], outdir: str, stem: str) -> Path:
    """Write the rows used by the plot as a CSV alongside the PNG."""
    output = Path(outdir)
    output.mkdir(parents=True, exist_ok=True)
    target = output / f"{stem}.csv"
    temporary = output / f".{stem}.csv.tmp"
    with temporary.open("w", encoding="utf-8", newline="") as stream:
        fields = dict.fromkeys(key for row in rows for key in row)
        writer = csv.DictWriter(stream, fieldnames=list(fields))
        writer.writeheader()
        writer.writerows(rows)
    os.replace(temporary, target)
    return target


def _difference(row: dict) -> float:
    return float(row["seeps_difference"] if "seeps_difference" in row else row["rmse_difference"])


def plot_precomputed_scorecard(
    rows: list[dict],
    variable_order: list[str],
    outdir: str,
    stem: str,
    title: str,
    reference_label: str,
    comparison_label: str,
    confidence_percent: float,
) -> Path:
    """Plot signed normalized score differences by variable and lead hour."""
    output = Path(outdir)
    output.mkdir(parents=True, exist_ok=True)
    target = output / f"{stem}.png"
    temporary = output / f".{stem}.png.tmp"

    variables = [name for name in variable_order if any(r["variable"] == name for r in rows)]
    hours = sorted({int(row["lead_hour"]) for row in rows})
    if not variables or not hours:
        raise ValueError("No selected scorecard rows to render")

    significant_values = [
        100.0 * abs(_difference(row))
        for row in rows if bool(row["significant"])
    ]
    all_values = [100.0 * abs(_difference(row)) for row in rows]
    # Non-significant values do not set the scale. Values outside the
    # significant range saturate at the corresponding end of the colormap.
    limit = max(significant_values or all_values, default=0.0)
    limit = max(limit, 1.0e-12)
    # Symmetric log scale: linear within +-linthresh, logarithmic beyond, so a
    # single large outlier does not wash out the typical differences. linthresh
    # is the median |difference| (at most 3 decades below the limit).
    linthresh = min(max(float(np.median(all_values)), 1.0e-3 * limit), limit)
    cmap = plt.get_cmap("coolwarm_r")  # Positive means the comparison has lower RMSE.
    norm = SymLogNorm(linthresh=linthresh, linscale=1.0, vmin=-limit, vmax=limit, clip=True, base=10)
    x_index = {hour: index for index, hour in enumerate(hours)}
    y_index = {name: index for index, name in enumerate(variables)}
    significant_positive = sum(
        bool(row["significant"]) and _difference(row) > 0 for row in rows
    )
    significant_negative = sum(
        bool(row["significant"]) and _difference(row) < 0 for row in rows
    )
    positive = sum(_difference(row) > 0 for row in rows)
    negative = sum(_difference(row) < 0 for row in rows)

    has_seeps = any("seeps_difference" in row for row in rows)
    metric = "score" if has_seeps else "RMSE"
    upper_air = bool(variables) and all(name.lower().endswith("hpa") for name in variables)
    legend_y = -0.065 if upper_air else -0.095
    if has_seeps:
        legend_y -= 0.06
    row_height = 0.22 if upper_air else 0.21
    height = max(3.0, row_height * len(variables) + 1.5)
    width = max(4.8, 0.34 * len(hours) + 2.5)
    fig, ax = plt.subplots(figsize=(width, height))
    fig.subplots_adjust(left=0.29, right=0.83, top=0.88, bottom=0.26 if has_seeps else 0.22)
    for row in rows:
        x = x_index[int(row["lead_hour"])]
        y = y_index[row["variable"]]
        significant = bool(row["significant"])
        difference = _difference(row)
        if significant:
            edge_color = SIGNIFICANT_REFERENCE_BETTER if difference < 0 else SIGNIFICANT_COMPARISON_BETTER
        else:
            edge_color = NOT_SIGNIFICANT_EDGE
        points = ax.scatter(
            [x], [y], marker="s", s=115 if significant else 90,
            c=[100.0 * difference],
            cmap=cmap, norm=norm, alpha=1.0 if significant else 0.5,
            edgecolors="none" if significant else edge_color,
            linewidths=0 if significant else 0.45,
        )
        if significant:
            # Strokes are centred on the square outline and the fill is drawn
            # last, so only their outer halves show: white halo, coloured ring,
            # then a white gap that keeps the ring visible against saturated fills.
            points.set_path_effects([
                patheffects.Stroke(linewidth=6.6, foreground="white"),
                patheffects.Stroke(linewidth=5.4, foreground=edge_color),
                patheffects.Stroke(linewidth=1.6, foreground="white"),
                patheffects.Normal(),
            ])
            # Pixel snapping shifts the fill but not the strokes; without it the gap is even.
            points.set_snap(False)

    ax.set_xticks(range(len(hours)), [str(hour) for hour in hours])
    ax.set_yticks(range(len(variables)), variables)
    ax.tick_params(axis="both", labelsize=8, pad=3)
    ax.set_xlabel("Forecast lead (hours)", fontsize=9, labelpad=1)
    ax.invert_yaxis()
    ax.set_xlim(-0.6, len(hours) - 0.4)
    ax.set_ylim(len(variables) - 0.5, -0.5)
    ax.set_xticks([index - 0.5 for index in range(len(hours) + 1)], minor=True)
    ax.set_yticks([index - 0.5 for index in range(len(variables) + 1)], minor=True)
    ax.grid(which="minor", color="#d7dce2", linewidth=0.6)
    ax.tick_params(which="minor", bottom=False, left=False)
    if has_seeps:
        first_seeps = min(y_index[row["variable"]] for row in rows if "seeps_difference" in row)
        if first_seeps:
            ax.axhline(first_seeps - 0.5, color="#929ba7", linewidth=1)
    ax.set_title(title, loc="left", x=-0.45, ha="left", weight="bold", fontsize=10, pad=9)

    colorbar = fig.colorbar(
        plt.cm.ScalarMappable(norm=norm, cmap=cmap), ax=ax,
        pad=0.035, fraction=0.045, shrink=0.68, aspect=28,
    )
    magnitudes = [v for v in (0.01, 0.03, 0.1, 0.3, 1, 3, 10, 30, 100) if 0.5 * linthresh < v <= limit]
    colorbar.set_ticks([-v for v in reversed(magnitudes)] + [0] + magnitudes)
    colorbar.ax.set_yticklabels([f"{t:g}" for t in colorbar.get_ticks()])
    colorbar.set_label(
        f"Normalized {metric} difference (%), symlog\n({reference_label} − {comparison_label})", fontsize=8
    )
    colorbar.ax.tick_params(labelsize=8)
    ax.legend(
        handles=[
            Line2D([], [], marker="s", linestyle="None", markerfacecolor="white",
                   markeredgecolor=SIGNIFICANT_COMPARISON_BETTER, markeredgewidth=1.8,
                   label=f"{comparison_label} lower {metric} (sig. {confidence_percent:g}%)"),
            Line2D([], [], marker="s", linestyle="None", markerfacecolor="white",
                   markeredgecolor=SIGNIFICANT_REFERENCE_BETTER, markeredgewidth=1.8,
                   label=f"{reference_label} lower {metric} (sig. {confidence_percent:g}%)"),
            Line2D([], [], marker="s", linestyle="None", markerfacecolor="white",
                   markeredgecolor=NOT_SIGNIFICANT_EDGE, markeredgewidth=0.6,
                   label="Not significant"),
        ],
        loc="upper center", bbox_to_anchor=(0.5, legend_y), ncol=3, frameon=False,
        fontsize=8, handletextpad=0.4, columnspacing=1.0,
    )
    fig.text(
        0.01, 0.045,
        f"Squares (+ / −): significant {significant_positive} / {significant_negative}; "
        f"all {positive} / {negative}.",
        ha="left", va="bottom", fontsize=7,
    )
    fig.text(
        0.01, 0.015,
        f"Positive values mean {comparison_label} has a lower {metric} than {reference_label}."
        if has_seeps else f"Positive values mean {comparison_label} has lower RMSE than {reference_label}.",
        ha="left", va="bottom", fontsize=7,
    )
    fig.savefig(temporary, format="png", dpi=150, bbox_inches="tight")
    plt.close(fig)
    if not temporary.is_file() or temporary.stat().st_size == 0:
        raise RuntimeError("Plot renderer did not produce a PNG")
    os.replace(temporary, target)
    return target
