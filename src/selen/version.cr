module Selen
  VERSION = "0.1.0"

  # All runtime data lives under this directory.
  # In tests, override via Selen.base_dir= before requiring other modules.
  @@base_dir : Path = Path.home / ".config" / "selen"

  def self.base_dir : Path
    @@base_dir
  end

  def self.base_dir=(path : Path) : Path
    @@base_dir = path
  end

  def self.selen_dir : Path
    @@base_dir
  end

  def self.gnupg_dir : Path
    @@base_dir / "gnupg"
  end

  def self.client_config_path : Path
    @@base_dir / "client.yml"
  end

  def self.server_config_path : Path
    @@base_dir / "server.yml"
  end
end
