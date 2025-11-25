#!/bin/sh
aws s3 sync output/merged/ s3://$S3_BUCKET/output/
