#!/data/data/com.termux/files/usr/bin/bash

# Color definitions
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
NC='\033[0m' # No Color

# Emoji definitions
CHECK="✅"
CROSS="❌"
GEAR="⚙️"
SEARCH="🔍"
WRENCH="🔧"
FOLDER="📂"
FILE="📝"
COMPUTER="💻"
PHONE="📱"
ROCKET="🚀"

# -----------------------------------------------
# 📦 STEP 1: Install Required Packages
# -----------------------------------------------
echo -e "${YELLOW}[${GEAR}] Installing required packages...${NC}"
pkg update -y && pkg upgrade -y
pkg install git clang zip nano binutils libc++ ndk-multilib llvm termux-api make -y
termux-setup-storage

# -----------------------------------------------
# 📂 STEP 2: Create Directory
# -----------------------------------------------
WORKDIR="/storage/emulated/0/template"
mkdir -p "$WORKDIR"
cd "$WORKDIR" || exit
echo -e "${GREEN}[${CHECK}] Created working directory: ${BLUE}$WORKDIR${NC}"

# -----------------------------------------------
# 📝 STEP 3: Get User Input
# -----------------------------------------------
echo -e "\n${YELLOW}${SEARCH} Enter your configuration:${NC}"

echo -ne "${CYAN}[${PHONE}] Package name (e.g., com.dts.freefireth): ${NC}"
read PACKAGE

echo -ne "${CYAN}[${SEARCH}] Search pattern (e.g., 73 6C 20 35 or 0x73,0x6C): ${NC}"
read SEARCH

echo -ne "${CYAN}[${WRENCH}] Replace pattern (same length as search): ${NC}"
read REPLACE

echo -ne "${CYAN}[${FILE}] Output filename (e.g., aim): ${NC}"
read FILENAME

# Universal hex pattern processor
process_hex() {
    local input="$1"
    # Remove all commas, spaces and 0x prefixes
    clean=${input//,/}
    clean=${clean// /}
    clean=${clean//0x/}
    
    # Pad single digits with leading zero
    clean=$(echo "$clean" | sed 's/\([0-9a-fA-F]\)\B/0\1/g')
    
    # Add 0x prefix every 2 characters
    formatted=$(echo "$clean" | sed 's/../0x&, /g' | sed 's/, $//')
    
    # Return both clean and formatted versions
    echo "$clean|$formatted"
}

# Process patterns
search_result=$(process_hex "$SEARCH")
SEARCH_CLEAN=${search_result%|*}
SEARCH_ARRAY=${search_result#*|}

replace_result=$(process_hex "$REPLACE")
REPLACE_CLEAN=${replace_result%|*}
REPLACE_ARRAY=${replace_result#*|}

# Verify lengths match
if [ ${#SEARCH_CLEAN} -ne ${#REPLACE_CLEAN} ]; then
    echo -e "\n${RED}[${CROSS}] Error: Pattern length mismatch!${NC}"
    echo -e "${YELLOW}Search: ${#SEARCH_CLEAN} bytes | Replace: ${#REPLACE_CLEAN} bytes${NC}"
    exit 1
fi

# Show processed patterns
echo -e "\n${GREEN}[${CHECK}] Configuration summary:${NC}"
echo -e "${BLUE}Package: ${CYAN}$PACKAGE${NC}"
echo -e "${BLUE}Search:  ${CYAN}$SEARCH_ARRAY${NC}"
echo -e "${BLUE}Replace: ${CYAN}$REPLACE_ARRAY${NC}"
echo -e "${BLUE}Output:  ${CYAN}$FILENAME${NC}"

# -----------------------------------------------
# 📝 STEP 4: Write mempatcher.c with user inputs
# -----------------------------------------------
echo -e "\n${YELLOW}[${FILE}] Generating memory patcher...${NC}"
cat > mempatcher.c << EOF
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdint.h>
#include <dirent.h>
#include <ctype.h>
#include <inttypes.h>

pid_t find_pid_by_name(const char *process_name) {
    DIR *dir = opendir("/proc");
    if (!dir) return -1;

    struct dirent *entry;
    while ((entry = readdir(dir)) != NULL) {
        if (!isdigit(entry->d_name[0])) continue;

        char path[256], cmdline[256];
        snprintf(path, sizeof(path), "/proc/%s/cmdline", entry->d_name);
        FILE *fp = fopen(path, "r");
        if (!fp) continue;

        fgets(cmdline, sizeof(cmdline), fp);
        fclose(fp);

        if (strstr(cmdline, process_name)) {
            closedir(dir);
            return (pid_t)atoi(entry->d_name);
        }
    }

    closedir(dir);
    return -1;
}

void search_and_edit_mem(pid_t pid, const char *pattern, const char *replacement, size_t len) {
    char maps_path[64], mem_path[64];
    FILE *maps;
    int mem;

    sprintf(maps_path, "/proc/%d/maps", pid);
    sprintf(mem_path, "/proc/%d/mem", pid);

    maps = fopen(maps_path, "r");
    if (!maps) {
        perror("Error opening memory maps");
        return;
    }

    mem = open(mem_path, O_RDWR);
    if (mem == -1) {
        perror("Error opening memory file");
        fclose(maps);
        return;
    }

    char line[256];
    uintptr_t start, end;
    while (fgets(line, sizeof(line), maps)) {
        if (strstr(line, "rw-p") == NULL && strstr(line, "rwxp") == NULL) continue;

        sscanf(line, "%lx-%lx", &start, &end);
        size_t size = end - start;

        uint8_t *buffer = malloc(size);
        if (!buffer) {
            printf("Warning: Memory allocation failed for region 0x%" PRIxPTR " - 0x%" PRIxPTR "\n", start, end);
            continue;
        }

        if (lseek(mem, start, SEEK_SET) == -1) {
            printf("Warning: Failed to seek to memory region at 0x%" PRIxPTR "\n", start);
            free(buffer);
            continue;
        }

        if (read(mem, buffer, size) != size) {
            printf("Warning: Could not read memory region at 0x%" PRIxPTR "\n", start);
            free(buffer);
            continue;
        }

        for (size_t i = 0; i <= size - len; i++) {
            if (memcmp(buffer + i, pattern, len) == 0) {
                uintptr_t addr = start + i;
                printf("Info: Pattern found at memory address: 0x%" PRIxPTR "\n", addr);

                if (replacement) {
                    if (lseek(mem, addr, SEEK_SET) != -1) {
                        if (write(mem, replacement, len) == len) {
                            printf("Success: Memory pattern replaced at 0x%" PRIxPTR "\n", addr);
                        } else {
                            printf("Error: Failed to write replacement at 0x%" PRIxPTR "\n", addr);
                        }
                    } else {
                        printf("Error: Failed to seek to replacement address 0x%" PRIxPTR "\n", addr);
                    }
                }
            }
        }

        free(buffer);
    }

    close(mem);
    fclose(maps);
}

int main() {
    const char *process_name = "$PACKAGE";
    printf("[🔍] Searching for process: %s\n", process_name);

    pid_t pid = find_pid_by_name(process_name);
    if (pid == -1) {
        printf("[❌] Process '%s' not found. Is the app running?\n", process_name);
        return 1;
    }

    printf("[✅] Found process with PID: %d\n", pid);

    const char pattern[] = {$SEARCH_ARRAY};
    const char replacement[] = {$REPLACE_ARRAY};
    size_t len = sizeof(pattern);

    printf("[⚡] Starting memory patch...\n");
    search_and_edit_mem(pid, pattern, replacement, len);
    printf("[🏁] Operation completed.\n");

    return 0;
}
EOF

# -----------------------------------------------
# 🔨 STEP 5: Compile for Multiple Architectures
# -----------------------------------------------
echo -e "\n${YELLOW}[${WRENCH}] Compiling for all architectures...${NC}"

compile_target() {
    local target=$1 name=$2 flags=$3
    echo -ne "${BLUE}[${COMPUTER}] Building ${CYAN}$name...${NC}"
    clang $flags mempatcher.c -o "${FILENAME}_${target}" 2>/dev/null
    if [ -f "${FILENAME}_${target}" ]; then
        echo -e " ${GREEN}${CHECK} Success!${NC}"
    else
        echo -e " ${RED}${CROSS} Failed${NC}"
    fi
}

compile_target "arm64" "ARM64 (64-bit phones)" ""
compile_target "arm32" "ARM32 (32-bit phones)" "--target=armv7-none-linux-androideabi -march=armv7-a"
compile_target "x86" "x86 (32-bit emulator)" "--target=i686-linux-android"
compile_target "x64" "x86_64 (64-bit emulator)" "--target=x86_64-linux-android"

# Clean up
rm -f mempatcher.c

# Final output
echo -e "\n${GREEN}[${ROCKET}] All done! Generated files in ${CYAN}$WORKDIR${NC}:"
ls -lh "${FILENAME}_"* | awk '{print $9}'
echo -e "\n${YELLOW}Run with: ${CYAN}./${FILENAME}_[architecture]${NC}"