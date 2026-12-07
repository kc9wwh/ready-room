# Branch Management Best Practices

This skill documents best practices for managing branches in the Ready Room repository to prevent confusion about branch status and merge states.

## Checking Branch Status

When you suspect branches might be stale or have been merged, use these commands to verify:

### 1. Check which branches are ahead/behind main
```bash
git branch -v
```

### 2. Verify if branches have been merged into main
```bash
# Check commits unique to a branch vs main
git log --oneline --graph --left-right main...branch-name

# Check if a branch has any commits not in main
git diff main..branch-name --name-only | wc -l
```

### 3. Verify branch merge status properly 
```bash
# Check if all commits in a branch are reachable from main
git merge-base --is-ancestor <branch-commit> main && echo "Merged" || echo "Not merged"
```

## Branch Cleanup Workflow

### Before deleting local branches:
1. Ensure the branch has been merged into main
2. Confirm there are no unique commits in the branch:
   ```bash
   git diff main..branch-name --name-only | wc -l
   ```
3. If the branch contains no unique commits, it's safe to delete

### To cleanup local branches:
```bash
git branch -d branch-name  # deletes if merged
git branch -D branch-name  # forces deletion (use with care)
```

### To cleanup remote branches:
```bash
git push origin --delete branch-name
```

## Important Notes

- Before deleting remote branches, confirm with the team that the changes have been successfully merged
- Use `git branch -v` to check status, which shows how many commits each branch is ahead/behind main
- Branches with 0 commits not on main are likely stale and can be safely deleted

## Common Pitfalls to Avoid

- Don't rely solely on `git branch -v` for merge status - it can be misleading
- Always double-check with explicit diff commands when in doubt
- Consider the context of recent merges (PRs) to verify branch state

This will help prevent confusion like the one we experienced today where branches appeared to be ahead but were actually already merged.