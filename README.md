# global_dengue_forecasting

Repository for Kraemer group hackathon to generate global dengue forecasts and assess spatiotemporal importance of predictors

This is the developer documentation. For information on datasets and file structure, see [docs/README.md](docs/README.md).

## Setup

Use [uv](https://astral.sh/uv), or you can use the `requirements.txt`

### Cluster setup

Using an interactive shell, install [geoglue](https://github.com/kraemer-lab/geoglue) into ~/geoglue-venv:

```shell
# choose your specific Python module string here
# geoglue requires python-version >= 3.11
module load Python/3.11

python3 -m venv geoglue-venv
source ~/geoglue-venv/bin/activate
pip install git+https://github.com/kraemer-lab/geoglue
```

## Cluster

As we are processing data for many countries, runs take place on the [ARC](https://arc-user-guide.readthedocs.io) cluster. To run a cluster job for a particular country (`iso3`) and `dataset`, here are the following steps:

```shell
# First we crop the dataset
ISO3=<iso3> ./crop.sh data/processed/WLD-*-dataset.nc

# Then we check for NaN values -- if there are many we should visualise it
# and see if this was a data processing issue
geoglue stats data/country/ISO3-*-dataset.nc

# Generate batch job submission scripts
./cluster/gen_sbatch.py data/country/ISO3-*-dataset.nc

# Push data to cluster
./cluster/push.sh data/country jobs

# Login to cluster
ssh arc-login

# Run the next command on the cluster
cd $DENGUE  # set DENGUE to the data folder which should be a clone of this repo to start with
./cluster/sbatch.sh jobs/ISO3-*-dataset.sh

# Pull data from the cluster
./cluster/pull.sh

# Check output
geoglue stats output/zs/ISO3-*-dataset.zs.nc

# If a single variable
ls output/zs/ISO3-*-dataset.zs.nc | geoglue merge -o output/merged/ISO3-dataset.nc

# If multiple variables (v1, v2, v3)
(for year in {2015..2025}; do
    echo output/zs/ISO3-$year-dataset.{v1,v2,v3}.zs.nc
done) | geoglue merge -o output/merged/ISO3-dataset.nc
```
