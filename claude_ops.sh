#!/bin/bash

#####################################################################
# Claude Code Operations Dashboard
#####################################################################
#
# Monitors and manages Claude Code data across all projects:
# - Memory files (CLAUDE.md, MEMORY.md) — what Claude knows
# - Conversation logs (.jsonl) — session transcripts
# - Settings and configuration
#
# Usage:
#   ./claude_ops.sh              # Full dashboard report
#   ./claude_ops.sh status       # Quick status summary
#   ./claude_ops.sh logs         # Conversation log details
#   ./claude_ops.sh memory       # Auto-memory files (MEMORY.md + topics)
#   ./claude_ops.sh files        # CLAUDE.md and MEMORY.md file locations
#   ./claude_ops.sh clean        # Interactive log cleanup
#   ./claude_ops.sh clean --dry  # Preview cleanup without deleting
#
#####################################################################

set -e

# Terminal colors
BLUE='\033[0;34m'
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

CLAUDE_DIR="$HOME/.claude"
PROJECTS_DIR="$CLAUDE_DIR/projects"
REPOS_DIR="$HOME/repositories"

# Format bytes to human readable
format_size() {
    local size=$1
    if [ -z "$size" ] || [ "$size" -eq 0 ] 2>/dev/null; then
        echo "0 B"
    elif [ "$size" -ge 1073741824 ]; then
        awk -v s=$size 'BEGIN {printf "%.1f GB", s/1024/1024/1024}'
    elif [ "$size" -ge 1048576 ]; then
        awk -v s=$size 'BEGIN {printf "%.1f MB", s/1024/1024}'
    elif [ "$size" -ge 1024 ]; then
        awk -v s=$size 'BEGIN {printf "%.1f KB", s/1024}'
    else
        echo "${size} B"
    fi
}

# Extract project name from encoded path
project_name() {
    local user=$(whoami)
    echo "$1" | sed "s/-Users-${user}-repositories-//" | sed "s/-Users-${user}/~global/"
}

# Resolve encoded project name to actual repo directory
# Claude encodes paths with hyphens: ilearned-ai → ilearned.ai, alameda-gop → alameda_gop
resolve_repo_path() {
    local name="$1"
    # Direct match first
    if [ -d "$REPOS_DIR/$name" ]; then
        echo "$REPOS_DIR/$name"
        return
    fi
    # Try common substitutions: hyphens → dots, underscores
    for variant in \
        $(echo "$name" | tr '-' '.') \
        $(echo "$name" | tr '-' '_') \
        $(echo "$name" | sed 's/-/_/g; s/_/-/g'); do
        if [ -d "$REPOS_DIR/$variant" ]; then
            echo "$REPOS_DIR/$variant"
            return
        fi
    done
    # Fuzzy: find a directory whose name matches with hyphens/dots/underscores normalized
    local normalized=$(echo "$name" | tr '._-' '___')
    for d in "$REPOS_DIR"/*/; do
        local dname=$(basename "$d" | tr '._-' '___')
        if [ "$dname" = "$normalized" ]; then
            echo "$d"
            return
        fi
    done
    echo ""
}

# ─────────────────────────────────────────────────────────────────
# STATUS: Quick health check
# ─────────────────────────────────────────────────────────────────
show_status() {
    echo -e "${BOLD}${BLUE}Claude Code Operations — Status${NC}\n"

    # Auto memory check
    local mem_setting=$(grep -o '"CLAUDE_CODE_DISABLE_AUTO_MEMORY"[[:space:]]*:[[:space:]]*"[^"]*"' "$CLAUDE_DIR/settings.json" 2>/dev/null | grep -o '"[^"]*"$' | tr -d '"')
    if [ "$mem_setting" = "0" ]; then
        echo -e "  Auto Memory: ${GREEN}ENABLED${NC}"
    else
        echo -e "  Auto Memory: ${RED}DISABLED${NC} — set CLAUDE_CODE_DISABLE_AUTO_MEMORY=0 in settings.json"
    fi

    echo ""
    echo -e "${BOLD}  Project                   Memory    Logs       Log Size${NC}"
    echo    "  ─────────────────────────────────────────────────────────"

    local total_log_size=0
    local total_log_count=0

    for dir in "$PROJECTS_DIR"/*/; do
        [ -d "$dir" ] || continue
        local name=$(project_name "$(basename "$dir")")

        # Memory status
        local has_claude_md="—"
        local has_memory_md="—"

        # Check for CLAUDE.md in the actual repo (or global)
        local repo_path=$(resolve_repo_path "$name")
        if [ "$name" = "~global" ]; then
            [ -s "$CLAUDE_DIR/CLAUDE.md" ] && has_claude_md="${GREEN}C${NC}"
        elif [ -f "$repo_path/CLAUDE.md" ] || [ -f "$repo_path/.claude/CLAUDE.md" ]; then
            has_claude_md="${GREEN}C${NC}"
        fi
        if [ -f "$dir/memory/MEMORY.md" ]; then
            has_memory_md="${GREEN}M${NC}"
        fi

        # Log stats
        local log_count=$(find "$dir" -maxdepth 1 -name "*.jsonl" 2>/dev/null | wc -l | tr -d ' ')
        local log_bytes=0
        if [ "$log_count" -gt 0 ]; then
            log_bytes=$(find "$dir" -maxdepth 1 -name "*.jsonl" -exec stat -f%z {} + 2>/dev/null | awk '{s+=$1}END{print s+0}')
        fi

        total_log_size=$((total_log_size + log_bytes))
        total_log_count=$((total_log_count + log_count))

        printf "  %-25s [%b|%b]     %-5s  %s\n" \
            "$name" "$has_claude_md" "$has_memory_md" \
            "$log_count" "$(format_size $log_bytes)"
    done

    echo    "  ─────────────────────────────────────────────────────────"
    printf "  %-25s         %-5s  %s\n" "TOTAL" "$total_log_count" "$(format_size $total_log_size)"
    echo ""
    echo -e "  ${DIM}Legend: C = CLAUDE.md  M = MEMORY.md  — = missing${NC}"
}

# ─────────────────────────────────────────────────────────────────
# LOGS: Detailed conversation log report
# ─────────────────────────────────────────────────────────────────
show_logs() {
    echo -e "${BOLD}${BLUE}Claude Code Operations — Conversation Logs${NC}\n"

    for dir in "$PROJECTS_DIR"/*/; do
        [ -d "$dir" ] || continue
        local name=$(project_name "$(basename "$dir")")
        local log_count=$(find "$dir" -maxdepth 1 -name "*.jsonl" 2>/dev/null | wc -l | tr -d ' ')

        [ "$log_count" -eq 0 ] && continue

        local log_bytes=$(find "$dir" -maxdepth 1 -name "*.jsonl" -exec stat -f%z {} + 2>/dev/null | awk '{s+=$1}END{print s+0}')
        local oldest=$(find "$dir" -maxdepth 1 -name "*.jsonl" -exec stat -f%Sm -t '%Y-%m-%d' {} + 2>/dev/null | sort | head -1)
        local newest=$(find "$dir" -maxdepth 1 -name "*.jsonl" -exec stat -f%Sm -t '%Y-%m-%d' {} + 2>/dev/null | sort | tail -1)

        echo -e "  ${GREEN}$name${NC}"
        echo "    Sessions: $log_count    Size: $(format_size $log_bytes)    Range: $oldest → $newest"

        # Show largest sessions
        echo "    Largest sessions:"
        find "$dir" -maxdepth 1 -name "*.jsonl" -exec stat -f'%z %Sm %N' -t '%Y-%m-%d' {} + 2>/dev/null | \
            sort -rn | head -3 | while read size date file; do
                local fname=$(basename "$file" .jsonl)
                local short_id="${fname:0:8}"
                echo "      ${short_id}…  $(format_size $size)  ($date)"
            done
        echo ""
    done
}

# ─────────────────────────────────────────────────────────────────
# MEMORY: Show auto-memory files only
# ─────────────────────────────────────────────────────────────────
show_memory() {
    echo -e "${BOLD}${BLUE}Claude Code Operations — Memory Files${NC}\n"

    for dir in "$PROJECTS_DIR"/*/; do
        [ -d "$dir" ] || continue
        local name=$(project_name "$(basename "$dir")")

        if [ -f "$dir/memory/MEMORY.md" ]; then
            local lines=$(wc -l < "$dir/memory/MEMORY.md" | tr -d ' ')
            local size=$(wc -c < "$dir/memory/MEMORY.md" | tr -d ' ')
            echo -e "  ${CYAN}$name${NC}"
            echo "    MEMORY.md:  $lines lines, $(format_size $size)"

            # Show topic files if any
            for topic in "$dir/memory/"*.md; do
                [ -f "$topic" ] || continue
                local tname=$(basename "$topic")
                [ "$tname" = "MEMORY.md" ] && continue
                local tlines=$(wc -l < "$topic" | tr -d ' ')
                echo "    └─ $tname:  $tlines lines"
            done
            echo ""
        fi
    done
}

# ─────────────────────────────────────────────────────────────────
# FILES: Show all CLAUDE.md and MEMORY.md file locations
# ─────────────────────────────────────────────────────────────────
show_files() {
    echo -e "${BOLD}${BLUE}Claude Code Operations — File Locations${NC}\n"

    # Global CLAUDE.md
    echo -e "  ${CYAN}Global${NC}"
    if [ -f "$CLAUDE_DIR/CLAUDE.md" ]; then
        local size=$(wc -c < "$CLAUDE_DIR/CLAUDE.md" | tr -d ' ')
        local lines=$(wc -l < "$CLAUDE_DIR/CLAUDE.md" | tr -d ' ')
        if [ "$size" -eq 0 ]; then
            echo -e "    CLAUDE.md:  ${DIM}Empty${NC}"
        else
            echo -e "    CLAUDE.md:  $lines lines, $(format_size $size)"
        fi
        echo -e "    ${DIM}$CLAUDE_DIR/CLAUDE.md${NC}"
    else
        echo -e "    CLAUDE.md:  ${DIM}Not found${NC}"
    fi
    echo ""

    # Per-project
    for dir in "$PROJECTS_DIR"/*/; do
        [ -d "$dir" ] || continue
        local name=$(project_name "$(basename "$dir")")
        local repo_path=$(resolve_repo_path "$name")
        local has_any=false

        echo -e "  ${CYAN}$name${NC}"

        # CLAUDE.md in repo
        for f in "$repo_path/CLAUDE.md" "$repo_path/.claude/CLAUDE.md"; do
            if [ -f "$f" ]; then
                local lines=$(wc -l < "$f" | tr -d ' ')
                local size=$(wc -c < "$f" | tr -d ' ')
                echo "    CLAUDE.md:  $lines lines, $(format_size $size)"
                echo -e "    ${DIM}$f${NC}"
                has_any=true
                break
            fi
        done

        # CLAUDE.local.md
        if [ -f "$repo_path/CLAUDE.local.md" ]; then
            local lines=$(wc -l < "$repo_path/CLAUDE.local.md" | tr -d ' ')
            local size=$(wc -c < "$repo_path/CLAUDE.local.md" | tr -d ' ')
            echo "    CLAUDE.local.md:  $lines lines, $(format_size $size)"
            echo -e "    ${DIM}$repo_path/CLAUDE.local.md${NC}"
            has_any=true
        fi

        # MEMORY.md
        if [ -f "$dir/memory/MEMORY.md" ]; then
            local lines=$(wc -l < "$dir/memory/MEMORY.md" | tr -d ' ')
            local size=$(wc -c < "$dir/memory/MEMORY.md" | tr -d ' ')
            echo "    MEMORY.md:  $lines lines, $(format_size $size)"
            echo -e "    ${DIM}$dir/memory/MEMORY.md${NC}"
            has_any=true

            # Show topic files if any
            for topic in "$dir/memory/"*.md; do
                [ -f "$topic" ] || continue
                local tname=$(basename "$topic")
                [ "$tname" = "MEMORY.md" ] && continue
                local tlines=$(wc -l < "$topic" | tr -d ' ')
                echo "    └─ $tname:  $tlines lines"
                echo -e "      ${DIM}$topic${NC}"
                has_any=true
            done
        fi

        if [ "$has_any" = false ]; then
            echo -e "    ${YELLOW}No CLAUDE.md or MEMORY.md found${NC}"
        fi
        echo ""
    done
}

# ─────────────────────────────────────────────────────────────────
# CLEAN: Interactive log cleanup per project
# ─────────────────────────────────────────────────────────────────
do_clean() {
    local dry_run=false
    [ "$1" = "--dry" ] && dry_run=true

    echo -e "${BOLD}${BLUE}Claude Code Operations — Log Cleanup${NC}\n"

    if $dry_run; then
        echo -e "  ${YELLOW}DRY RUN — no files will be deleted${NC}\n"
    fi

    for dir in "$PROJECTS_DIR"/*/; do
        [ -d "$dir" ] || continue
        local name=$(project_name "$(basename "$dir")")
        local log_count=$(find "$dir" -maxdepth 1 -name "*.jsonl" 2>/dev/null | wc -l | tr -d ' ')

        [ "$log_count" -eq 0 ] && continue

        local log_bytes=$(find "$dir" -maxdepth 1 -name "*.jsonl" -exec stat -f%z {} + 2>/dev/null | awk '{s+=$1}END{print s+0}')

        # Check memory coverage
        local has_memory="NO"
        local repo_path=$(resolve_repo_path "$name")
        if [ -f "$dir/memory/MEMORY.md" ] || [ -f "$repo_path/CLAUDE.md" ] || [ -f "$repo_path/.claude/CLAUDE.md" ]; then
            has_memory="YES"
        fi

        echo -e "  ${GREEN}$name${NC}"
        echo "    Sessions: $log_count    Size: $(format_size $log_bytes)    Memory docs: $has_memory"

        if [ "$has_memory" = "NO" ]; then
            echo -e "    ${YELLOW}⚠  No CLAUDE.md or MEMORY.md — review logs before deleting${NC}"
        fi

        if $dry_run; then
            echo -e "    ${DIM}Would delete $log_count files ($(format_size $log_bytes))${NC}"
        else
            read -p "    Delete $log_count log files? (y/N) " confirm
            if [[ "$confirm" =~ ^[Yy]$ ]]; then
                find "$dir" -maxdepth 1 -name "*.jsonl" -delete
                echo -e "    ${GREEN}✓ Deleted${NC}"
            else
                echo -e "    ${DIM}Skipped${NC}"
            fi
        fi
        echo ""
    done
}

# ─────────────────────────────────────────────────────────────────
# FULL: Dashboard (default)
# ─────────────────────────────────────────────────────────────────
show_full() {
    show_status
    echo ""
    show_files
    echo ""
    show_logs
}

# ─────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────
case "${1:-full}" in
    status)  show_status ;;
    logs)    show_logs ;;
    memory)  show_memory ;;
    files)   show_files ;;
    clean)   do_clean "$2" ;;
    full)    show_full ;;
    *)
        echo "Usage: claude_ops.sh [status|logs|memory|files|clean|clean --dry|full]"
        echo ""
        echo "  status       Quick project overview with memory and log counts"
        echo "  logs         Detailed conversation log report per project"
        echo "  memory       Show auto-memory files (MEMORY.md + topic files)"
        echo "  files        Show all CLAUDE.md and MEMORY.md file locations"
        echo "  clean        Interactive log cleanup per project"
        echo "  clean --dry  Preview cleanup without deleting"
        echo "  full         Full dashboard (default)"
        exit 1
        ;;
esac
