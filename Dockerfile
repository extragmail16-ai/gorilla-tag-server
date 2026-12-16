FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL -o /tmp/g.zip https://github.com/godotengine/godot/releases/download/4.4.1-stable/Godot_v4.4.1-stable_linux.x86_64.zip \
 && unzip -q /tmp/g.zip -d /tmp && mv /tmp/Godot_v4.4.1-stable_linux.x86_64 /usr/local/bin/godot && chmod +x /usr/local/bin/godot && rm /tmp/g.zip
WORKDIR /app
COPY . /app
RUN godot --headless --path /app --import || true
CMD ["godot", "--headless", "--path", "/app", "res://server.tscn"]
