#!/bin/bash
set -e

# Ensure we are in the script's directory
cd "$(dirname "$0")" || exit 1

echo "======================================"
echo " Push papra-rus-best to GitHub"
echo "======================================"
echo ""

# Prompt for GitHub credentials
read -rp "Enter your GitHub username: " GITHUB_USER
read -rp "Enter repository name [papra-rus-best]: " REPO_NAME
REPO_NAME=${REPO_NAME:-papra-rus-best}
read -rsp "Enter your GitHub Personal Access Token: " GITHUB_TOKEN
echo ""

# Validate input
if [ -z "$GITHUB_USER" ] || [ -z "$GITHUB_TOKEN" ]; then
  echo "Error: GitHub username and token are required."
  exit 1
fi

# Initialize git if needed
if git rev-parse --git-dir >/dev/null 2>&1; then
  echo "Git repository already initialized."
else
  # A previous failed init may have left a broken .git directory
  if [ -e .git ]; then
    echo "Removing broken .git directory..."
    rm -rf .git
  fi
  echo "Initializing git repository..."
  git init
fi

# Fix ownership mismatch that causes "dubious ownership" on TrueNAS
if [ -d .git ]; then
  DIR_OWNER=$(stat -c %u .)
  DIR_GROUP=$(stat -c %g .)
  if [ "$(stat -c %u .git)" != "$DIR_OWNER" ] || [ "$(stat -c %g .git)" != "$DIR_GROUP" ]; then
    echo "Fixing .git ownership to match parent directory..."
    chown -R "${DIR_OWNER}:${DIR_GROUP}" .git
  fi
fi

# Add directory to git safe list (extra safety for TrueNAS/TrueNAS Scale)
git config --global --add safe.directory "$(pwd)" 2>/dev/null || true

# Configure git user (required for commit)
echo "Configuring git user..."
git config user.email "papra-rus-best@localhost"
git config user.name "Papra Rus Best"

# Add all files
echo "Adding files to git..."
git add .

# Commit if there are changes
if git diff --cached --quiet; then
  echo "No changes to commit."
else
  echo "Committing files..."
  git commit -m "Initial commit: Papra with Russian OCR and DPI fix"
fi

# Set remote with token for push
echo "Configuring remote origin..."
git remote remove origin 2>/dev/null || true
git remote add origin "https://${GITHUB_USER}:${GITHUB_TOKEN}@github.com/${GITHUB_USER}/${REPO_NAME}.git"

# Push to main branch
echo "Pushing to GitHub..."
git branch -M main
git push -u origin main

# Remove token from remote URL for security
git remote set-url origin "https://github.com/${GITHUB_USER}/${REPO_NAME}.git"

echo ""
echo "======================================"
echo " Pushed successfully!"
echo "======================================"
echo ""
echo "Repository: https://github.com/${GITHUB_USER}/${REPO_NAME}"
echo ""
echo "Next steps:"
echo "1. Enable Actions package write permissions:"
echo "   https://github.com/${GITHUB_USER}/${REPO_NAME}/settings/actions"
echo "   -> Workflow permissions -> Read and write permissions -> Save"
echo ""
echo "2. Wait for the build to complete:"
echo "   https://github.com/${GITHUB_USER}/${REPO_NAME}/actions"
echo ""
echo "3. Make the package public (optional but recommended for TrueNAS):"
echo "   https://github.com/${GITHUB_USER}?tab=packages"
echo "   -> papra-rus-best -> Package settings -> Change visibility -> Public"
echo ""
echo "4. Update docker-compose.yml to use the prebuilt image:"
echo "   image: ghcr.io/${GITHUB_USER}/${REPO_NAME}:latest"
echo ""
echo "5. On TrueNAS run:"
echo "   docker compose pull"
echo "   docker compose up -d"
echo ""
