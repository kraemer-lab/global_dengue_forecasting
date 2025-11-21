#!/bin/bash
# Generate sbatch script
#

usage() {
    cat <<EOF
Usage:
  gen_sbatch.sh ISO3 YEAR DATASET [--resampling remapbil|remapdis|off] [--operation OPERATION]

Positional arguments:
  ISO3          Three–letter country code
  YEAR          Year (e.g., 2020)
  DATASET       Dataset name

Optional arguments:
  --resampling  Resampling method: remapbil | remapdis | off
  --operation   Operation name, default=weighted_mean(coverage_weight=area_spherical_km2,default_weight=0)
EOF
}

# ---- Defaults ----
resampling="remapbil"
operation="weighted_mean(coverage_weight=area_spherical_km2,default_weight=0)"

# Positional
if [[ $# -lt 3 ]]; then
    usage
    exit 1
fi

ISO3="$(echo $1 | tr [:lower:] [:upper:])"
ISO3_lower="$(echo $ISO3 | tr [:upper:] [:lower:])"
YEAR=$2
DATASET=$3
shift 3

# Options
while [[ $# -gt 0 ]]; do
    case "$1" in
        --resampling)
            resampling="$2"
            shift 2
            ;;
        --operation)
            operation="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1"
            usage
            exit 1
            ;;
    esac
done

if [[ "$DATASET" = seasonal_forecast_monthly* ]]; then
    TIME=02:00:00
else
    TIME=01:00:00
fi

cat << EOF
#SBATCH --partition=short
#SBATCH --job-name=$ISO3-$YEAR-$DATASET
#SBATCH --time=$TIME

module load CDO
module load Python/3.11

source ~/geoglue-venv/bin/activate
pushd "$CLUSTER_DATA/global_dengue_forecasting" > /dev/null
geoglue zonalstats data/country/$ISO3-$YEAR-$DATASET.nc $ISO3 \\
  --weights data/worldpop/${ISO3_lower}_pop.nc \\
  --operation "$operation" \\
  --output output/zonalstats/$ISO3-$YEAR-$DATASET.zs.nc \\
  --resampling $resampling
popd > /dev/null
EOF
