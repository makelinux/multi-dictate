#!/bin/bash
# Installation script for voice dictation tool
#
# This script:
# - Installs system dependencies
# - Installs Python dependencies
# - Sets up the application in /opt/dictate
# - Creates a systemd service for auto-start on boot
# - Creates system-wide command 'dictate'

set -e  # Exit on error

echo "Multi-Dictate - Installation Script"
echo "==================================="

# Check if running with proper permissions
if [ "$EUID" -eq 0 ]; then
   echo "Please run this script as a normal user (without sudo)."
   echo "The script will ask for sudo permission when needed."
   exit 1
fi

common_packages=(
    sox
    xdotool
    gsettings-desktop-schemas
)

if [ -f /etc/fedora-release ]; then
    echo "Detected distribution: Fedora"

    if rpm -q pipewire &>/dev/null; then
        echo "PipeWire detected - installing PulseAudio compatibility layer..."
        sudo dnf install -y pipewire-pulseaudio --allowerasing
    else
        echo "Installing with PulseAudio..."
        sudo dnf install -y pulseaudio
    fi
    sudo dnf install -y \
        "${common_packages[@]}" \
        python3-tkinter \
        python3-devel \
        pulseaudio-utils

elif [ -f /etc/debian_version ]; then
    echo "Detected distribution: Debian/Ubuntu"
    sudo apt update

    # Check if using PipeWire or PulseAudio
    if dpkg -l pipewire &>/dev/null 2>&1; then
        echo "PipeWire detected - installing with PulseAudio compatibility..."
        sudo apt install -y pipewire-pulse
    else
        echo "Installing with PulseAudio..."
        sudo apt install -y pulseaudio
    fi
    sudo apt install -y \
        "${common_packages[@]}" \
        x11-xkb-utils \
        python3-tk \
        python3-dev \
        pulseaudio-utils

elif [ -f /etc/arch-release ]; then
    echo "Detected distribution: Arch"
    echo "Installing system packages..."

    # Arch typically uses PipeWire by default in newer installations
    if pacman -Q pipewire &>/dev/null 2>&1; then
        echo "PipeWire detected - installing with PulseAudio compatibility..."
        sudo pacman -S --needed pipewire-pulse
    else
        echo "Installing with PulseAudio..."
        sudo pacman -S --needed pulseaudio
    fi
    sudo pacman -S --needed \
        "${common_packages[@]}" \
        xorg-xkbcomp \
        xorg-setxkbmap \
        tk \
        python \
        pulseaudio-utils \
        pipewire-pulse

else
    echo "Warning: Unknown distribution. Please install dependencies manually."
    echo "Common packages needed: ${common_packages[@]}"
    echo "Plus XKB tools, Python GUI toolkit, and audio utilities for your distribution."
    echo "If using PipeWire, install pipewire-pulse/pipewire-pulseaudio instead of pulseaudio."
fi

# Install Python dependencies
echo ""
echo "Installing Python dependencies..."
python3 -m pip install --user -r requirements.txt

if ! python3 -c 'from box import Box'; then
    echo "Cannot import Box. Repair conflicting packages with:" >&2
    echo "  python3 -m pip uninstall box" >&2
    echo "  python3 -m pip install --user --force-reinstall python-box" >&2
    exit 1
fi

# Test for missing components
if ! command -v setxkbmap &> /dev/null || ! command -v xkbcomp &> /dev/null; then
    echo "WARNING: XKB tools missing - keyboard layout detection may not work"
fi

if ! command -v pactl &> /dev/null; then
    echo "WARNING: Audio utilities missing - audio recording will not work"
    echo "Please install pulseaudio-utils or pipewire-pulse for your distribution"
fi

if ! python3 -c "from kbd_utils import get_current_keyboard_layout" 2>/dev/null; then
    echo "WARNING: Layout detection failed"
fi

# Ensure global input source tracking for layout detection
if [ "$(gsettings get org.gnome.desktop.input-sources per-window 2>/dev/null)" = "true" ]; then
    echo "Switching input sources to global mode for layout detection..."
    gsettings set org.gnome.desktop.input-sources per-window false
fi
gsettings reset org.gnome.desktop.input-sources mru-sources 2>/dev/null

echo ""
echo "Setting up application..."

# Create user config directory
CONFIG_DIR="$HOME/.config/multi-dictate"
echo "Creating configuration directory..."
mkdir -p "$CONFIG_DIR"

# Copy configuration files to user directory
if [ ! -f "$CONFIG_DIR/dictate.yaml" ]; then
    echo "Installing default configuration..."
    cp dictate.yaml "$CONFIG_DIR/"
fi

# Copy keyboard configuration
cp keyboard.yaml "$CONFIG_DIR/"

# Install the Python package
echo "Installing multi-dictate package..."
python3 -m pip install --user -e .

# Install desktop entry for GUI launchers
if [ -f multi-dictate.desktop ]; then
    echo "Installing desktop entry..."
    DESKTOP_DIR="$HOME/.local/share/applications"
    mkdir -p "$DESKTOP_DIR"
    sed "s|Exec=%h/.local/bin/multi-dictate|Exec=$HOME/.local/bin/multi-dictate|g" multi-dictate.desktop > "$DESKTOP_DIR/multi-dictate.desktop"
fi

# Set up systemd service
echo ""
echo "Setting up systemd service..."

# Create user systemd directory if it doesn't exist
mkdir -p ~/.config/systemd/user/

# Copy service file to user directory
cp dictate.service ~/.config/systemd/user/

# Reload systemd daemon
systemctl --user daemon-reload

# Enable the service to start on boot
echo "Enabling dictate service to start on boot..."
systemctl --user enable dictate.service

# Start the service now
echo "Starting dictate service..."
systemctl --user start dictate.service

# Check service status
sleep 2
if systemctl --user is-active --quiet dictate.service; then
    echo ""
    echo "✅ Installation successful!"
    echo ""
    echo "The dictation service is now running and will start automatically on boot."
    echo ""
    echo "Usage:"
    echo "  - Service status: systemctl --user status dictate.service"
    echo "  - Stop service:   systemctl --user stop dictate.service"
    echo "  - Start service:  systemctl --user start dictate.service"
    echo "  - View logs:      journalctl --user -u dictate.service -f"
    echo "  - Run manually:   multi-dictate [options]"
    echo ""
    echo "Default keybindings:"
    echo "  - Super+F9:      Toggle speech echo on/off"
    echo "  - Super+F10:     Start manual recording"
    echo "  - Super+F11:     Stop recording"
    echo "  - Super+F12:     Toggle recording"
    echo "  - Ctrl+Shift+S:  Record until silence detected"
    echo ""
    echo "Configuration file: $CONFIG_DIR/dictate.yaml"
else
    echo ""
    echo "⚠️  Warning: Service installation completed but the service failed to start."
    echo "Check the logs with: journalctl --user -u dictate.service -xe"
fi
