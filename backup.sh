#!/bin/bash

# =============================================================================
# backup.sh
# Purpose: Creates a MySQL database backup and uploads it to an S3 bucket.
#
# Usage: Run this script on your EC2 instance while containers are running:
#   chmod +x backup.sh
#   ./backup.sh
#
# Requirements:
#   - Docker must be running with the MySQL container up
#   - AWS CLI must be installed and configured (run: aws configure)
#   - Your S3 bucket must already exist
# =============================================================================

# Exit immediately if any command fails
set -e


# -----------------------------------------------------------------------------
# SECTION 1: Configuration
# -----------------------------------------------------------------------------

# The name of your MySQL container (must match container_name in compose file)
CONTAINER_NAME="mysql"

# The database to back up (must match MYSQL_DATABASE in your .env file)
DB_NAME="wordpress"

# The MySQL root user — we use root for backups because it has full access
DB_USER="root"

# S3 bucket name
S3_BUCKET="wordpress-backup-udoka-2026"

# Local folder on EC2 where backup files are saved before uploading
BACKUP_DIR="/home/ubuntu/backups"


# -----------------------------------------------------------------------------
# SECTION 2: Generate a Timestamped Filename
# We use the current date and time in the filename so each backup is unique
# and you can easily tell when it was made.
# Example output: backup-2026-03-15-1430.sql
# -----------------------------------------------------------------------------

# $(date +%Y-%m-%d-%H%M) runs the date command and formats it as:
# Year-Month-Day-HourMinute → 2026-03-15-1430
TIMESTAMP=$(date +%Y-%m-%d-%H%M)
BACKUP_FILENAME="backup-${TIMESTAMP}.sql"
BACKUP_FILEPATH="${BACKUP_DIR}/${BACKUP_FILENAME}"

echo "========================================"
echo " MySQL Backup Script"
echo "========================================"
echo ""
echo "Timestamp   : $TIMESTAMP"
echo "Database    : $DB_NAME"
echo "Output file : $BACKUP_FILEPATH"
echo "S3 bucket   : s3://$S3_BUCKET"
echo ""


# -----------------------------------------------------------------------------
# SECTION 3: Create the Backup Directory
# If the /home/ubuntu/backups folder doesn't exist yet, create it.
# The -p flag means: create parent folders too if needed, and don't error
# if the folder already exists.
# -----------------------------------------------------------------------------

echo "[1/3] Preparing backup directory..."
mkdir -p "$BACKUP_DIR"
echo "Backup directory ready: $BACKUP_DIR"


# -----------------------------------------------------------------------------
# SECTION 4: Run mysqldump Inside the MySQL Container
# We use 'docker exec' to run a command inside the running MySQL container
# without having to SSH into it separately.
#
# mysqldump exports the entire database as a .sql file — it contains all the
# SQL commands needed to recreate the database from scratch.
#
# The -p flag with no space before the password is intentional mysqldump syntax.
# We read the root password from the .env file so it's not hardcoded here.
# -----------------------------------------------------------------------------

echo ""
echo "[2/3] Creating database dump..."

# Load environment variables from .env file so we can read the root password
# This assumes backup.sh is run from the same folder as your .env file
if [ -f .env ]; then
    export $(grep -v '^#' .env | xargs)
else
    echo "ERROR: .env file not found."
    echo "Make sure you run this script from the folder containing your .env file."
    exit 1
fi

# Run mysqldump inside the MySQL container and save output to our backup file
# docker exec runs a command inside a running container
# mysqldump exports the database as SQL statements
docker exec "$CONTAINER_NAME" \
    mysqldump -u "$DB_USER" -p"${MYSQL_ROOT_PASSWORD}" "$DB_NAME" \
    > "$BACKUP_FILEPATH"

echo "Database dump saved to: $BACKUP_FILEPATH"


# -----------------------------------------------------------------------------
# SECTION 5: Upload the Backup to S3
# We use the AWS CLI to upload the backup file to your S3 bucket.
# The 'aws s3 cp' command copies a local file to S3.
#
# The S3 path format is: s3://bucket-name/filename
# After this runs, you can see the file in your S3 bucket in the AWS console.
# -----------------------------------------------------------------------------

echo ""
echo "[3/3] Uploading backup to S3..."

aws s3 cp "$BACKUP_FILEPATH" "s3://${S3_BUCKET}/${BACKUP_FILENAME}"

echo ""
echo "========================================"
echo " Backup complete!"
echo ""
echo " File : $BACKUP_FILENAME"
echo " S3   : s3://${S3_BUCKET}/${BACKUP_FILENAME}"
echo ""
echo " To verify, run:"
echo "   aws s3 ls s3://${S3_BUCKET}"
echo "========================================"
