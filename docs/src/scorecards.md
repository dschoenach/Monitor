# Scorecards

`Run_verobs_all` can generate an optional WebgraF `Scorecards` entry from
Monitor's joint significance calculation. Enable it with `SCORECARDS=T` and
`SIGN_TEST_JOINT=T` in the experiment environment file. At least two
experiments must be listed in `EXP`; `DISPLAY_EXP` must contain the same
number of unique names in the same order. The first experiment in `EXP` is the
reference, and each remaining experiment is compared with it.

## Configure an experiment

Python 3 and Matplotlib are needed only when scorecards are enabled.
Start from the tracked environment template, then make a working copy:

```bash
cd scr
cp Env_exp Env_exp_scorecards
cd ..
```

Edit `Env_exp_scorecards` for the data and experiments being compared. Set
`EXP` and `DISPLAY_EXP` in matching order, set `SCORECARDS=T`, and ensure
`SIGN_TEST_JOINT=T`. Enable scorecards for either or both domains by including
`GEN` in `SURFPLOT` and/or `TEMPPLOT`; set `SURFPAR` and/or `TEMPPAR` to the
parameters to include. The corresponding `SURFSELECTION` or `TEMPSELECTION`
must include `ALL`, and `SURFINI_HOURS` or `TEMPINI_HOURS` must include `ALL`.
For example, the tracked `Env_exp` already enables `GEN`, joint significance,
and `ALL` for both domains; add the scorecard setting and supply at least two
experiments in `EXP` and matching unique display names in `DISPLAY_EXP`.

From the repository root, create and activate a Python environment for the
renderer:

```bash
python3 -m venv .venv-scorecards
source .venv-scorecards/bin/activate
python -m pip install -r src/python/requirements-scorecards.txt
export SCORECARD_PYTHON="$PWD/.venv-scorecards/bin/python"
```

Then run Monitor from `scr/` with the working environment file:

```bash
cd scr
./Run_verobs_all Env_exp_scorecards
```

The renderer uses the all-station (`station_scope=0`), `ALL` selection, and
`ALL` initial-time exports. It writes PNG and CSV files to
`WebgraF/<PROJECT>/Scorecards/` and keeps the selected versioned text exports
in `WebgraF/<PROJECT>/Scorecards/data/`. CSV files contain paired-case counts
for each lead. The default upper-air levels are 300, 500, 700, and 850 hPa;
override them with `SCORECARD_LEVELS`, for example
`SCORECARD_LEVELS="925,850,700,500"`. Period choices are shown in WebgraF
when multiple periods are generated; files retain their period in their names.
The scorecard header shows the verified period as written to the export's
`period_text` metadata. It is the same text as the `Period:` line of the
default plots; for `PERIOD_TYPE=1` that is the first and last date found in
the data, not `SDATE` and `EDATE`.

The plotted value is exactly
`100 * (mean reference-case RMSE - mean comparison-case RMSE) / mean of both
case RMSEs`, where each case RMSE is calculated over the paired observations.
Positive values mean the comparison has lower RMSE. A red outline marks
significance at the configured confidence level where the reference has lower
RMSE, and a blue outline where the comparison has lower RMSE. The color scale uses
significant values when available, and values outside the scale saturate at
its endpoints. The footer counts positive and negative squares among
significant values and among all values; exact zeros are excluded.

Monitor's joint-significance exporter writes schema version 1 for RMSE
exports and version 2 for surface exports with SEEPS enabled. The renderer
reads both versions.

## Surface precipitation SEEPS

Set `SCORECARD_SEEPS_CLIMATOLOGY` in the experiment environment to the path
of a VOBS climatology table. SEEPS rows for the selected 1, 3, 6, 12, and
24 hour precipitation accumulations appear below the existing surface scores.
Monitor uses the same matched forecasts and observations as the RMSE calculation,
and includes a pair in SEEPS when its station, accumulation, valid UTC hour,
and calendar month have a climatology entry. Averages give equal weight to
stations within each forecast case and to cases at each lead. The plot and
`seeps_difference` CSV column use the same normalized difference and paired
confidence interval as the RMSE rows. Positive values mean lower SEEPS in the
comparison experiment, and the CSV stores the difference as a fraction.

Build the climatology from years outside the verification period. For example,
on Atos, fetch each year and month from Arcus into a separate directory and
pool the historical observations for the same calendar month.

```bash
archive=/scratch/fi4h/monitor-seeps/vobs
year=2025
month=10
aws s3 sync "s3://verif/vobs/$year/$month/" "$archive/$year-$month/" \
  --endpoint=https://arcus-s3.nsc.liu.se \
  --exclude '*' --include "vobs$year$month????" --only-show-errors

python3 src/python/build_seeps_climatology.py \
  --start-year 2020 --end-year 2025 \
  --output /scratch/fi4h/monitor-seeps/seeps_climatology.txt "$archive"
```

The builder estimates the dry fraction and the two-thirds quantile of wet
amounts. It uses a dry threshold of 0.25 mm for 24 hours and 0.1 mm for shorter
accumulations, requires at least 60 reports per entry, and retains dry fractions
from 0.10 to 0.85. It puts amounts equal to the wet quantile in the light
category and skips entries with no heavier observation. The penalty matrix is
from [Rodwell et al. (2010), equation 15](https://doi.org/10.1002/qj.656).
