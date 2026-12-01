#!/bin/bash

# Lyrics fetcher script - Iterates over music files and downloads lyrics
# Usage: ./lyrics_fetcher.sh <directory> [--override]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MUSIC_DIR=""
OVERRIDE_MODE=false

# Parse arguments
if [ -z "$1" ]; then
    echo "ERROR: No directory provided."
    echo "Usage: $0 <directory> [--override]"
    exit 1
else
    MUSIC_DIR="$1"
fi

# Check for override flag
if [ "$2" = "--override" ]; then
    OVERRIDE_MODE=true
    echo "Override mode enabled - will fetch lyrics even if files exist"
fi

# Validate directory
if [[ ! -d "$MUSIC_DIR" ]]; then
    echo "ERROR: Directory does not exist: $MUSIC_DIR"
    exit 1
fi

# Check dependencies
if ! command -v ffprobe &> /dev/null; then
    echo "ERROR: ffprobe not found. Install ffmpeg package."
    exit 1
fi

if ! command -v jq &> /dev/null; then
    echo "ERROR: jq not found. Install jq package."
    exit 1
fi

if ! command -v curl &> /dev/null; then
    echo "ERROR: curl not found. Install curl package."
    exit 1
fi

# Function to get lyrics from lrclib.net
downloadLrc() {
    local track_name="$1"
    local artist_name="$2" 
    local album_name="$3"
    local duration_ms="$4"
    local file_base_name="$5"

    # Convert duration from milliseconds to seconds
    local duration=$((duration_ms / 1000))

    # URL encode the parameters
    local encoded_track_name=$(echo "$track_name" | jq -sRr @uri)
    local encoded_artist_name=$(echo "$artist_name" | jq -sRr @uri)
    local encoded_album_name=$(echo "$album_name" | jq -sRr @uri)

    # API URL
    local url="https://lrclib.net/api/get?track_name=${encoded_track_name}&artist_name=${encoded_artist_name}&album_name=${encoded_album_name}&duration=${duration}"

    # Request lyrics from API
    local response=$(curl -A "Lyrics Fetcher v1.0" -s -w "%{http_code}" "$url")
    
    # Check HTTP status
    local http_code="${response: -3}"
    local response_body="${response:0:${#response}-3}"

    if [[ "$http_code" -eq 200 ]]; then
        # Extract synchronized lyrics first, fallback to plain lyrics
        local synced_lyrics=$(jq -r '.syncedLyrics // empty' <<< "$response_body")
        
        if [[ -n "$synced_lyrics" && "$synced_lyrics" != "null" ]]; then
            echo "$synced_lyrics" > "${file_base_name}.lrc"
            return 0
        else
            local plain_lyrics=$(jq -r '.plainLyrics // empty' <<< "$response_body")
            if [[ -n "$plain_lyrics" && "$plain_lyrics" != "null" ]]; then
                echo "$plain_lyrics" > "${file_base_name}.txt"
                return 0
            fi
        fi
    fi
    
    return 1
}

# Function to extract metadata from music file
extract_metadata() {
    local file_path="$1"
    
    # Use ffprobe to extract metadata
    local metadata=$(ffprobe -v quiet -print_format json -show_format "$file_path" 2>/dev/null)
    
    if [[ $? -ne 0 ]]; then
        return 1
    fi
    
    # Extract fields with fallback values
    local title=$(echo "$metadata" | jq -r '.format.tags.title // .format.tags.TITLE // empty')
    local artist=$(echo "$metadata" | jq -r '.format.tags.artist // .format.tags.ARTIST // empty') 
    local album=$(echo "$metadata" | jq -r '.format.tags.album // .format.tags.ALBUM // empty')
    local duration=$(echo "$metadata" | jq -r '.format.duration // empty')
    
    # Convert duration to milliseconds
    if [[ -n "$duration" && "$duration" != "null" ]]; then
        duration=$(echo "$duration * 1000 / 1" | bc 2>/dev/null || echo "0")
    else
        duration="0"
    fi
    
    # If metadata is missing, try to extract from filename
    if [[ -z "$title" || "$title" == "null" ]]; then
        local basename=$(basename "$file_path" | sed 's/\.[^.]*$//')
        if [[ "$basename" == *" - "* ]]; then
            title="${basename#* - }"
            if [[ -z "$artist" || "$artist" == "null" ]]; then
                artist="${basename%% - *}"
            fi
        else
            title="$basename"
        fi
    fi
    
    # Output metadata as tab-separated values
    printf '%s\t%s\t%s\t%s\n' "$title" "$artist" "$album" "$duration"
}

# Function to check if lyrics file exists
lyrics_exists() {
    local base_name="$1"
    [[ -f "${base_name}.lrc" ]] || [[ -f "${base_name}.txt" ]]
}

# Function to process a single music file
process_file() {
    local file_path="$1"
    local filename=$(basename "$file_path")
    local file_without_ext="${file_path%.*}"
    
    echo "Processing: $filename"
    
    # Check if lyrics already exist and skip if not in override mode
    if ! $OVERRIDE_MODE && lyrics_exists "$file_without_ext"; then
        echo "  Skipped: Lyrics already exist"
        return 0
    fi
    
    # Extract metadata
    local metadata=$(extract_metadata "$file_path")
    if [[ $? -ne 0 || -z "$metadata" ]]; then
        echo "  Failed: Could not extract metadata"
        return 1
    fi
    
    # Parse metadata
    local title=$(echo "$metadata" | cut -f1)
    local artist=$(echo "$metadata" | cut -f2) 
    local album=$(echo "$metadata" | cut -f3)
    local duration=$(echo "$metadata" | cut -f4)
    
    # Validate required fields
    if [[ -z "$title" || -z "$artist" ]]; then
        echo "  Failed: Missing title or artist information"
        return 1
    fi
    
    # Download lyrics
    if downloadLrc "$title" "$artist" "$album" "$duration" "$file_without_ext"; then
        if [[ -f "${file_without_ext}.lrc" ]]; then
            echo "  Success: Downloaded synchronized lyrics"
        elif [[ -f "${file_without_ext}.txt" ]]; then
            echo "  Success: Downloaded plain text lyrics"
        fi
    else
        echo "  Failed: No lyrics found"
        return 1
    fi
}

# Main processing loop
echo "Scanning directory: $MUSIC_DIR"
echo "Override mode: $OVERRIDE_MODE"
echo ""

# Find music files (common formats)
file_count=0
success_count=0
failed_count=0
skipped_count=0

# Use find to locate music files
while IFS= read -r -d '' file; do
    ((file_count++))
    
    if process_file "$file"; then
        if lyrics_exists "${file%.*}"; then
            ((success_count++))
        else
            ((skipped_count++))
        fi
    else
        ((failed_count++))
    fi
    
    echo ""
done < <(find "$MUSIC_DIR" -type f \( -iname "*.mp3" -o -iname "*.flac" -o -iname "*.m4a" -o -iname "*.ogg" -o -iname "*.wav" -o -iname "*.wma" \) -print0)

# Summary
echo "Processing complete!"
echo "Files processed: $file_count"
echo "Lyrics downloaded: $success_count" 
echo "Lyrics not found: $failed_count"
echo "Files skipped: $skipped_count"

exit 0
