#!/bin/bash

# Ollama Docker Setup Script with TUI for macOS
# Usage: curl -fsSL https://raw.githubusercontent.com/YOUR_USERNAME/REPO_NAME/main/install.sh | bash

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
DIM='\033[2m'
NC='\033[0m'

CONTAINER_NAME="ollama"
OLLAMA_PORT=11434
GUM_VERSION="0.17.0"
GUM_PATH=""

# Get model description (bash 3.2 compatible - no associative arrays)
get_model_description() {
    case "$1" in
        gemma3)         echo "Google's Gemma 3 - Fast & capable (4GB)" ;;
        llama3.2)       echo "Meta's Llama 3.2 - Latest Llama (2GB)" ;;
        mistral)        echo "Mistral 7B - Great all-rounder (4GB)" ;;
        phi3)           echo "Microsoft Phi-3 - Small & efficient (2GB)" ;;
        qwen2.5)        echo "Alibaba Qwen 2.5 - Multilingual (4GB)" ;;
        codellama)      echo "Meta CodeLlama - For coding (4GB)" ;;
        deepseek-coder) echo "DeepSeek Coder - Code specialist (1GB)" ;;
        llava)          echo "LLaVA - Vision model (4GB)" ;;
        mixtral)        echo "Mixtral 8x7B - MoE powerhouse (26GB)" ;;
        llama3.1)       echo "Meta Llama 3.1 8B - Powerful (4GB)" ;;
        *)              echo "Unknown model" ;;
    esac
}

# Ordered list of models for display
MODELS=(
    "gemma3"
    "llama3.2"
    "mistral"
    "phi3"
    "qwen2.5"
    "codellama"
    "deepseek-coder"
    "llava"
    "mixtral"
    "llama3.1"
)

print_banner() {
    echo ""
    echo -e "${CYAN}╔═══════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║   ${NC}${BLUE}Ollama Docker Setup${NC}${CYAN}   │   ${NC}${DIM}macOS${NC}${CYAN}        ║${NC}"
    echo -e "${CYAN}╚═══════════════════════════════════════════╝${NC}"
    echo ""
}

print_step() {
    echo -e "${YELLOW}➜${NC} $1"
}

print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

print_error() {
    echo -e "${RED}✗${NC} $1"
}

cleanup() {
    if [[ -n "$GUM_PATH" && "$GUM_PATH" != "gum" ]]; then
        # GUM_PATH is tmp_dir/gum_version_Darwin_arch/gum, so go up 2 levels
        rm -rf "$(dirname "$(dirname "$GUM_PATH")")" 2>/dev/null || true
    fi
}

cleanup_on_error() {
    echo ""
    print_error "Installation failed."
    cleanup
    exit 1
}

trap cleanup_on_error ERR
trap cleanup EXIT

# Download gum if not present
ensure_gum() {
    if command -v gum &> /dev/null; then
        GUM_PATH="gum"
        return 0
    fi

    print_step "Downloading gum TUI toolkit..."

    local arch
    if [[ $(uname -m) == "arm64" ]]; then
        arch="arm64"
    else
        arch="x86_64"
    fi

    local url="https://github.com/charmbracelet/gum/releases/download/v${GUM_VERSION}/gum_${GUM_VERSION}_Darwin_${arch}.tar.gz"
    local tmp_dir=$(mktemp -d)

    if curl -fsSL "$url" | tar -xz -C "$tmp_dir" 2>/dev/null; then
        GUM_PATH="${tmp_dir}/gum_${GUM_VERSION}_Darwin_${arch}/gum"
        chmod +x "$GUM_PATH"
        print_success "gum downloaded"
    else
        print_error "Failed to download gum"
        exit 1
    fi
}

# TUI model selection with gum
select_models_gum() {
    echo ""

    # Build options array with descriptions
    local options=()
    for model in "${MODELS[@]}"; do
        options+=("${model} - $(get_model_description "$model")")
    done

    echo -e "${BLUE}Select models to install ${DIM}(space to select, enter to confirm)${NC}"
    echo ""

    # Use gum choose with multi-select
    local selected
    selected=$("$GUM_PATH" choose --no-limit --height=12 --cursor-prefix="○ " --selected-prefix="◉ " "${options[@]}")

    if [ -z "$selected" ]; then
        print_error "No models selected"
        exit 1
    fi

    # Extract model names from selection
    SELECTED_MODELS=()
    while IFS= read -r line; do
        model_name=$(echo "$line" | cut -d' ' -f1)
        SELECTED_MODELS+=("$model_name")
    done <<< "$selected"
}

# Check Docker installation
check_docker() {
    print_step "Checking Docker installation..."

    if ! command -v docker &> /dev/null; then
        print_error "Docker is not installed"
        echo ""
        echo "  Install Docker Desktop from:"
        echo "  https://www.docker.com/products/docker-desktop/"
        echo ""
        echo "  Or via Homebrew:"
        echo "  brew install --cask docker"
        exit 1
    fi
    print_success "Docker is installed"

    print_step "Checking Docker daemon..."
    if ! docker info &> /dev/null; then
        print_step "Docker daemon is not running, starting Docker Desktop..."
        open -a Docker

        # Wait for Docker daemon to be ready (max 60 seconds)
        local max_wait=60
        local count=0
        while ! docker info &> /dev/null; do
            if [ $count -ge $max_wait ]; then
                print_error "Docker daemon failed to start within ${max_wait}s"
                echo ""
                echo "  Please start Docker Desktop manually and try again."
                exit 1
            fi
            sleep 2
            ((count+=2))
        done
    fi
    print_success "Docker daemon is running"
}

# Setup Ollama container
setup_ollama() {
    print_step "Setting up Ollama container..."

    # Remove existing container if present
    if docker ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "  ${DIM}Removing existing container...${NC}"
        docker stop ${CONTAINER_NAME} > /dev/null 2>&1 || true
        docker rm ${CONTAINER_NAME} > /dev/null 2>&1 || true
    fi

    echo -e "  ${DIM}Pulling Ollama image...${NC}"
    docker pull ollama/ollama:latest

    echo -e "  ${DIM}Starting container with CORS='*'...${NC}"
    docker run -d \
        --name ${CONTAINER_NAME} \
        -p ${OLLAMA_PORT}:${OLLAMA_PORT} \
        -e OLLAMA_ORIGINS="*" \
        -v ollama_data:/root/.ollama \
        --restart unless-stopped \
        ollama/ollama:latest > /dev/null

    print_success "Ollama container started"
}

# Wait for Ollama to be ready
wait_for_ollama() {
    print_step "Waiting for Ollama to initialize..."

    local max_retries=30
    local count=0

    while [ $count -lt $max_retries ]; do
        if curl -s http://localhost:${OLLAMA_PORT}/api/tags > /dev/null 2>&1; then
            print_success "Ollama is ready"
            return 0
        fi
        ((count++))
        sleep 2
    done

    print_error "Ollama failed to start"
    exit 1
}

# Pull selected models
pull_models() {
    echo ""
    echo -e "${BLUE}Installing ${#SELECTED_MODELS[@]} model(s)...${NC}"
    echo ""

    for model in "${SELECTED_MODELS[@]}"; do
        print_step "Pulling ${model}..."

        # Use gum spin for nice loading animation
        "$GUM_PATH" spin --spinner dot --title "Downloading ${model}..." -- \
            docker exec ${CONTAINER_NAME} ollama pull ${model}

        print_success "${model} installed"
    done
}

# Print final summary
print_summary() {
    echo ""
    echo -e "${GREEN}╔═══════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║         Installation Complete! 🎉         ║${NC}"
    echo -e "${GREEN}╚═══════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "  ${BLUE}Ollama API${NC}     http://localhost:${OLLAMA_PORT}"
    echo -e "  ${BLUE}CORS${NC}           Enabled for all origins (*)"
    echo -e "  ${BLUE}Models${NC}         ${SELECTED_MODELS[*]}"
    echo ""
    echo -e "  ${YELLOW}Commands${NC}"
    echo -e "  ${DIM}────────────────────────────────────────────${NC}"
    echo "  Test API      curl http://localhost:${OLLAMA_PORT}/api/tags"
    echo "  Chat          docker exec -it ${CONTAINER_NAME} ollama run ${SELECTED_MODELS[0]}"
    echo "  List models   docker exec ${CONTAINER_NAME} ollama list"
    echo "  Pull more     docker exec ${CONTAINER_NAME} ollama pull <model>"
    echo "  Stop          docker stop ${CONTAINER_NAME}"
    echo "  Start         docker start ${CONTAINER_NAME}"
    echo ""
}

# Main execution
main() {
    print_banner

    # Check Docker first
    check_docker

    echo ""

    # Ensure gum is installed
    ensure_gum

    # Reattach to tty if running via pipe (curl | bash)
    if [ ! -t 0 ]; then
        exec < /dev/tty
    fi

    # Model selection
    select_models_gum

    echo ""
    echo -e "${DIM}Selected: ${SELECTED_MODELS[*]}${NC}"
    echo ""

    # Confirm installation
    "$GUM_PATH" confirm "Proceed with installation?" || exit 0

    echo ""

    # Setup and install
    setup_ollama
    wait_for_ollama
    pull_models
    print_summary
}

main "$@"
