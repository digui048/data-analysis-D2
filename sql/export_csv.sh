#!/usr/bin/env bash
# =====================================================================
# export_csv.sh
# Runs all the queries of sql/03_exports.sql with the mysql command-line
# client and saves each result as CSV in data/processed/.
# Alternative to exporting them one by one from DBeaver / Workbench.
#
# Usage (from the repo root, in Git Bash or a Linux terminal):
#   bash sql/export_csv.sh
#
# Settings (environment variables):
#   MYSQL       path to the mysql client  (default: mysql)
#   LOGIN_PATH  saved login, created with
#               mysql_config_editor set --login-path=delivery2 --host=127.0.0.1 --user=root --password
#               (default: delivery2)
#   DB          schema with the *_clean tables (default: delivery2)
#
# Requires: 01_cleaning.sql already run on that schema.
# =====================================================================
set -euo pipefail

MYSQL="${MYSQL:-mysql}"
LOGIN_PATH="${LOGIN_PATH:-delivery2}"
DB="${DB:-delivery2}"
SQL_FILE="sql/03_exports.sql"
OUT_DIR="data/processed"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if [ ! -f "$SQL_FILE" ]; then
  echo "Run this script from the root of the repo." >&2
  exit 1
fi
mkdir -p "$OUT_DIR"

# Split 03_exports.sql into one file per export. Each block starts at its
# header line "-- EXPORT n -> data/processed/<name>.csv".
awk -v dir="$TMP_DIR" '
  /^-- EXPORT [0-9]+ -> / {
    n = split($0, parts, "/")
    name = parts[n]
    sub(/\.csv.*/, "", name)
    out = dir "/" name ".sql"
    print name > (dir "/list.txt")
  }
  out != "" { print > out }
' "$SQL_FILE"

# Run each query. mysql --batch prints tab-separated values with a header
# and NULL for missing values -> convert to CSV with empty NULLs.
while read -r name; do
  "$MYSQL" --login-path="$LOGIN_PATH" --batch --default-character-set=utf8mb4 "$DB" \
    < "$TMP_DIR/$name.sql" \
    | tr -d '\r' \
    | awk 'BEGIN { FS = "\t"; OFS = "," }
           { for (i = 1; i <= NF; i++) if ($i == "NULL") $i = ""; $1 = $1; print }' \
    > "$OUT_DIR/$name.csv"
  rows=$(( $(wc -l < "$OUT_DIR/$name.csv") - 1 ))
  printf '%-16s %8d rows\n' "$name.csv" "$rows"
done < "$TMP_DIR/list.txt"
