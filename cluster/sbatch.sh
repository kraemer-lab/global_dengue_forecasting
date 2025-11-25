#!/bin/bash
for file in "$@"; do
    echo "Starting job from $file"
    sbatch "$file"
done
