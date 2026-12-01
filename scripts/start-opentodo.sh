#!/bin/bash

OPENTODO_DIR="/home/marouane/docker/opentodo"
LOG_FILE="/home/marouane/ollama.log"

cleanup() {
    echo ""
    echo "🛑 Shutting down services..."
    if [ -d "$OPENTODO_DIR" ]; then
        cd "$OPENTODO_DIR" && doas docker compose down
    fi
    if kill -0 "$OLLAMA_PID" 2>/dev/null; then
        echo "Stopping Ollama (PID: $OLLAMA_PID)..."
        kill "$OLLAMA_PID"
        wait "$OLLAMA_PID" 2>/dev/null
    fi
    echo "✅ All services stopped cleanly. Goodbye!"
    exit 0
}

trap cleanup SIGINT SIGTERM

pkill ollama 2>/dev/null
sleep 1

echo "🧠 Starting Ollama (CPU-Optimized)..."
OLLAMA_NUM_THREADS=12 \
OMP_NUM_THREADS=12 \
OLLAMA_HOST=172.20.0.1:11434 \
OLLAMA_CONTEXT_LENGTH=32768 \
OLLAMA_FLASH_ATTENTION=1 \
OLLAMA_KEEP_ALIVE=-1 \
OLLAMA_MAX_LOADED_MODELS=1 \
OLLAMA_NUM_PARALLEL=1 \
OLLAMA_VULKAN=false \
CUDA_VISIBLE_DEVICES="" \
ollama serve > "$LOG_FILE" 2>&1 &
OLLAMA_PID=$!

echo "⏳ Waiting for Ollama to initialize..."
READY=false
for i in $(seq 1 15); do
    if curl -s -f -o /dev/null "http://172.20.0.1:11434/api/tags"; then
        READY=true
        break
    fi
    sleep 1
done

if [ "$READY" = false ]; then
    echo "❌ ERROR: Ollama failed to start within 15 seconds."
    echo "Check the log file at: $LOG_FILE"
    cleanup
fi
echo "✅ Ollama is ready and listening on port 11434."

echo "🧠 Pre-loading custom model into memory..."
# IMPORTANT: Use the name of the custom model you created (e.g., qwen-opentodo)
OLLAMA_HOST=172.20.0.1:11434 ollama run qwen-opentodo "hello" > /dev/null 2>&1
echo "✅ Model loaded into RAM."

echo "🐳 Starting OpenTodo via Docker..."
cd "$OPENTODO_DIR" || { echo "❌ ERROR: Directory $OPENTODO_DIR not found!"; cleanup; }
doas docker compose up -d

sleep 3

echo ""
echo "======================================================"
echo "🎉 EVERYTHING IS RUNNING!"
echo ""
echo "👉 OpenTodo Web UI: http://localhost:8095"
echo "👉 AI Endpoint:     http://host.docker.internal:11434/v1"
echo "👉 Model Name:      qwen-opentodo"
echo ""
echo "💡 To watch Ollama think in real-time, run:"
echo "   tail -f $LOG_FILE"
echo ""
echo "Press [Ctrl+C] to stop all services gracefully."
echo "======================================================"
echo ""

while true; do sleep 1; done
