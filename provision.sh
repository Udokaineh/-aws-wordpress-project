#!/bin/bash

# =============================================================================
# provision.sh
# Purpose: Prepares a fresh Ubuntu EC2 instance to run the WordPress + MySQL
#          application using Docker and Docker Compose.
#
# Usage: Run this script once after SSHing into your EC2 instance:
#   chmod +x provision.sh
#   sudo ./provision.sh
#
# Safe to re-run: Each section checks if the task is already done before
# doing it again, so running this script twice will not cause problems.
# =============================================================================

# Exit immediately if any command fails.
# This prevents the script from continuing after an error.
set -e

echo "========================================"
echo " WordPress Server Provisioning Script"
echo "========================================"


# -----------------------------------------------------------------------------
# SECTION 1: Update System Packages
# Before installing anything, we refresh the package list so we get the latest
# versions. Then we upgrade any outdated packages already on the system.
# -----------------------------------------------------------------------------
echo ""
echo "[1/5] Updating system packages..."

sudo apt-get update -y
sudo apt-get upgrade -y

echo "System packages updated."


# -----------------------------------------------------------------------------
# SECTION 2: Install Docker
# We check if Docker is already installed first. If it is, we skip this step.
# If not, we follow the official Docker installation method for Ubuntu:
# add Docker's GPG key (for security), add their apt repository, then install.
# -----------------------------------------------------------------------------
echo ""
echo "[2/5] Installing Docker..."

if command -v docker &> /dev/null; then
    echo "Docker is already installed. Skipping."
else
    # Install packages needed to add a new apt repository over HTTPS
    sudo apt-get install -y \
        ca-certificates \
        curl \
        gnupg \
        lsb-release

    # Add Docker's official GPG key so apt can verify downloaded packages
    sudo mkdir -p /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | \
        sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg

    # Add Docker's apt repository to our sources list
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
      https://download.docker.com/linux/ubuntu \
      $(lsb_release -cs) stable" | \
      sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

    # Refresh package list again (now includes Docker's repo) then install
    sudo apt-get update -y
    sudo apt-get install -y docker-ce docker-ce-cli containerd.io

    # Allow the 'ubuntu' user to run Docker without sudo
    sudo usermod -aG docker ubuntu

    echo "Docker installed successfully."
fi


# -----------------------------------------------------------------------------
# SECTION 3: Install Docker Compose
# Docker Compose lets us define and run multiple containers (WordPress + MySQL)
# using a single docker-compose.yml file instead of long docker run commands.
# We install the plugin version (v2), which integrates with Docker directly.
# -----------------------------------------------------------------------------
echo ""
echo "[3/5] Installing Docker Compose..."

if docker compose version &> /dev/null; then
    echo "Docker Compose is already installed. Skipping."
else
    sudo apt-get install -y docker-compose-plugin
    echo "Docker Compose installed successfully."
fi


# -----------------------------------------------------------------------------
# SECTION 4: Install the AWS CLI
# The AWS CLI lets us interact with AWS services from the terminal — in
# particular, we need it for the backup.sh script to upload files to S3.
# We check if it is already installed before doing anything.
# -----------------------------------------------------------------------------
echo ""
echo "[4/5] Installing AWS CLI..."

if command -v aws &> /dev/null; then
    echo "AWS CLI is already installed. Skipping."
else
    sudo apt-get install -y unzip

    # Download the official AWS CLI v2 installer
    curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
    unzip /tmp/awscliv2.zip -d /tmp
    sudo /tmp/aws/install

    # Clean up the downloaded files
    rm -rf /tmp/awscliv2.zip /tmp/aws

    echo "AWS CLI installed successfully."
fi


# -----------------------------------------------------------------------------
# SECTION 5: Mount EBS Volume and Prepare Directories
# The EBS volume is our persistent storage for MySQL. Data written inside a
# Docker container is lost when the container is removed — but data written
# to the mounted EBS volume survives restarts, crashes, and container rebuilds.
#
# We check if the volume is already mounted before trying to mount it again.
# The device name is typically /dev/xvdf but may vary — check with: lsblk
# -----------------------------------------------------------------------------
echo ""
echo "[5/5] Setting up EBS volume and directories..."

MOUNT_POINT="/mnt/mysql-data"
DEVICE="/dev/xvdf"

# Create the mount point directory if it doesn't already exist
sudo mkdir -p "$MOUNT_POINT"

# Check if the volume is already mounted at our mount point
if mountpoint -q "$MOUNT_POINT"; then
    echo "EBS volume is already mounted at $MOUNT_POINT. Skipping."
else
    # Check if the device exists before trying to mount it
    if [ -b "$DEVICE" ]; then
        echo "Mounting $DEVICE to $MOUNT_POINT..."
        sudo mount "$DEVICE" "$MOUNT_POINT"
        echo "EBS volume mounted successfully."
    else
        echo "WARNING: Device $DEVICE not found."
        echo "Make sure your EBS volume is attached in the AWS console."
        echo "Use 'lsblk' to find the correct device name."
        echo "The application will still work, but MySQL data won't be persistent."
    fi
fi

# Create the directory where WordPress files will live
sudo mkdir -p /home/ubuntu/wordpress

# Give the ubuntu user ownership of the wordpress directory
sudo chown -R ubuntu:ubuntu /home/ubuntu/wordpress

# Give Docker permission to write MySQL data to the EBS mount point
# 999 is the default UID/GID used by the MySQL container internally
sudo chown -R 999:999 "$MOUNT_POINT"
sudo chmod 755 "$MOUNT_POINT"

echo "Directories configured."


# -----------------------------------------------------------------------------
# DONE
# -----------------------------------------------------------------------------
echo ""
echo "========================================"
echo " Provisioning complete!"
echo ""
echo " Next steps:"
echo "  1. Log out and back in (so Docker group takes effect)"
echo "  2. Run: aws configure  (to set up S3 access)"
echo "  3. Copy docker-compose.yml and .env to /home/ubuntu/wordpress/"
echo "  4. cd /home/ubuntu/wordpress && docker compose up -d"
echo "========================================"
