#!/bin/bash

# Script to check branch status and identify stale branches
# Usage: ./check-branches.sh

echo "Checking branch status..."
echo "========================"

# Get all remote branches
echo "Remote branches:"
git branch -r | grep -v '->' | sed 's/origin\///'

echo ""
echo "Local branches with status:"
git branch -v

echo ""
echo "Checking for stale local branches (branches with 0 commits not on main):"
git branch --format='%(refname:short)' | while read branch; do
  if [[ "$branch" != "main" ]]; then
    # Check if branch has commits not on main
    commit_count=$(git diff --name-only main..$branch | wc -l)
    if [ "$commit_count" = "0" ]; then
      echo "  ⚠️  $branch: No unique commits (likely stale)"
    fi
  fi
done

echo ""
echo "Checking merge status of all branches:"
for branch in $(git branch --format='%(refname:short)' | grep -v main); do
  if [[ "$branch" != "main" ]]; then
    # Check commits in branch that are not in main (should be 0 if merged)
    commits_not_in_main=$(git log --oneline main..$branch | wc -l)
    if [ "$commits_not_in_main" = "0" ]; then
      echo "  ✅ $branch: All commits in main (merged)"
    else
      echo "  ⚠️  $branch: Has $commits_not_in_main commits not in main"
    fi
  fi
done