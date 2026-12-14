#!/usr/bin/env python3
"""Build station SEEPS climatology from historical VOBS files."""

import argparse
from collections import Counter, defaultdict
from contextlib import suppress
from datetime import datetime
import math
import os
from pathlib import Path
import re
from tempfile import NamedTemporaryFile


VOBS_NAME = re.compile(r"vobs(\d{10})")
ACCUMULATIONS = {"PE1": 1, "PE3": 3, "PE6": 6, "PE12": 12, "PE24": 24, "PE": 12, "PD": 24}
DRY_THRESHOLDS = {1: 0.1, 3: 0.1, 6: 0.1, 12: 0.1, 24: 0.25}


def station_precipitation(path):
    with path.open(encoding="ascii") as stream:
        header = next(stream).split()
        nstations = int(header[0])
        version = int(header[2]) if len(header) > 2 else 0
        if version == 4:
            fields = [next(stream).split() for _ in range(int(next(stream)))]
            columns = {}
            for index, (parameter, hours) in enumerate(fields, 4):
                if parameter in ACCUMULATIONS and int(hours) == ACCUMULATIONS[parameter]:
                    columns[int(hours)] = index
        elif version in (0, 1, 2):
            next(stream)  # Number of upper-air levels
            columns = {12: 10}
        else:
            raise ValueError(f"{path}: unsupported VOBS version {version}")
        stations = {}
        for _ in range(nstations):
            fields = next(stream).split()
            station = int(fields[0])
            if station <= 0:
                continue
            for hours, index in columns.items():
                amount = float(fields[index])
                if 0 <= amount <= 500:
                    stations[station, hours] = amount
        return stations.items()


def climatology(paths, min_samples):
    histogram = defaultdict(Counter)
    for valid, path in paths:
        for (station, hours), amount in station_precipitation(path):
            histogram[station, hours, valid.hour][amount] += 1

    for (station, hours, hour), counts in sorted(histogram.items()):
        dry = DRY_THRESHOLDS[hours]
        samples = sum(counts.values())
        if samples < min_samples:
            continue
        p_dry = sum(count for amount, count in counts.items() if amount < dry) / samples
        if not 0.10 <= p_dry <= 0.85:
            continue
        wet = sorted((amount, count) for amount, count in counts.items() if amount >= dry)
        rank = math.ceil(2 * sum(count for _, count in wet) / 3)
        for heavy_threshold, count in wet:
            rank -= count
            if rank <= 0:
                break
        if heavy_threshold < wet[-1][0]:
            yield station, hours, hour, dry, heavy_threshold, p_dry, samples


def build(inputs, output, start_year, end_year, min_samples, only_month=None):
    months = defaultdict(dict)
    for source in inputs:
        if not source.exists():
            raise FileNotFoundError(source)
        for path in source.rglob("vobs*") if source.is_dir() else [source]:
            match = VOBS_NAME.fullmatch(path.name)
            if not match or not path.is_file():
                continue
            valid = datetime.strptime(match[1], "%Y%m%d%H")
            if start_year <= valid.year <= end_year and only_month in (None, valid.month):
                months[valid.month].setdefault(valid, path)
    if not months:
        raise ValueError("no historical VOBS files selected")

    temporary = None
    try:
        with NamedTemporaryFile(mode="w", dir=output.parent, delete=False, encoding="ascii") as stream:
            temporary = Path(stream.name)
            stream.write(f"# SEEPS VOBS climatology | baseline {start_year}-{end_year}\n")
            stream.write("# month station hours valid_hour dry_mm heavy_mm p_dry samples\n")
            total = 0
            for month, paths in sorted(months.items()):
                rows = 0
                for station, hours, hour, dry, heavy, p_dry, samples in climatology(sorted(paths.items()), min_samples):
                    stream.write(f"{month} {station} {hours} {hour} {dry:g} {heavy:.10g} {p_dry:.10g} {samples}\n")
                    rows += 1
                total += rows
                print(f"Month {month:02}: {len(paths)} VOBS files, {rows} climatology rows", flush=True)
            if not total:
                raise ValueError("no station, accumulation and hour met the climatology criteria")
        os.chmod(temporary, 0o644)
        temporary.replace(output)
    finally:
        if temporary is not None:
            with suppress(FileNotFoundError):
                temporary.unlink()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--start-year", required=True, type=int)
    parser.add_argument("--end-year", required=True, type=int)
    parser.add_argument("--month", type=int, choices=range(1, 13))
    parser.add_argument("--min-samples", type=int, default=60)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("inputs", nargs="+", type=Path)
    args = parser.parse_args()
    if args.start_year > args.end_year or args.min_samples < 2:
        parser.error("expected start year <= end year and at least two samples")
    try:
        build(args.inputs, args.output, args.start_year, args.end_year, args.min_samples, args.month)
    except (OSError, ValueError, IndexError, StopIteration) as exc:
        parser.exit(1, f"SEEPS climatology build failed: {exc}\n")


if __name__ == "__main__":
    main()
