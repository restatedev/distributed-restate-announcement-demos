#!/bin/bash

# Get the logs list output
output=$(restatectl logs list)

# Extract lines starting with digits (L-ID column starts with a number)
echo "$output" | grep -E '^\s*[0-9]+' | while read -r line; do
    # Use awk to extract L-ID (field 1) and FROM (field 3)
    lid=$(echo "$line" | awk '{print $1}')
    from=$(echo "$line" | awk '{print $3 - 1}')

    echo "Running: restatectl snapshots create --trim-log --min-lsn $from $lid"
    restatectl snapshots create --trim-log --min-lsn "$from" "$lid"
done