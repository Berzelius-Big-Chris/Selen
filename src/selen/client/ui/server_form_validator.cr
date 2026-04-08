module Selen
  module Client
    module UI
      # Validates add-server form fields. No Crysterm dependency — safe to require from specs.
      module ServerFormValidator
        record Result,
          valid   : Bool,
          name    : String,
          host    : String,
          port    : Int32,
          error   : String do

          def valid? : Bool
            valid
          end
        end

        DEFAULT_PORT = 4433

        def self.validate(name : String, host : String, port_str : String) : Result
          name     = name.strip
          host     = host.strip
          port_str = port_str.strip
          port_str = DEFAULT_PORT.to_s if port_str.empty?

          return Result.new(false, name, host, 0, "server name cannot be empty.") if name.empty?
          return Result.new(false, name, host, 0, "host cannot be empty.")         if host.empty?

          port = port_str.to_i?
          return Result.new(false, name, host, 0, "port must be a number (1-65535).") unless port
          return Result.new(false, name, host, 0, "port must be between 1 and 65535.") unless (1..65535).includes?(port)

          Result.new(true, name, host, port, "")
        end
      end
    end
  end
end
