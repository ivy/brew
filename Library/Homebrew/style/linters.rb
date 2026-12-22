# typed: strict
# frozen_string_literal: true

module Homebrew
  module Style
    # In CI `brew style` takes ~70s on Homebrew/brew and ~140s on the official
    # taps, nearly all of it RuboCop; each of these linters needs a few seconds.
    SHELLCHECK_TIMEOUT = 60
    SHFMT_TIMEOUT = 60
    ARBITRE_TIMEOUT = 30
    # arbitre reads an actionlint config, which is what Homebrew's official taps have.
    ARBITRE_CONFIGS = %w[arbitre.yaml actionlint.yaml].freeze
    private_constant :ARBITRE_CONFIGS

    sig {
      params(
        executable: T.any(String, Pathname),
        args:       T::Array[T.any(String, Pathname)],
        files:      T::Array[Pathname],
        timeout:    Integer,
      ).returns(SystemCommand::Result)
    }
    private_class_method def self.run_linter(executable, args, files, timeout:)
      system_command executable, args: [*args, *files], print_stderr: false, timeout:
    rescue Timeout::Error
      raise Timeout::Error, "#{File.basename(executable)} did not finish within #{timeout}s on " \
                            "#{files.length} file(s)."
    end

    sig {
      params(
        files:           T::Array[Pathname],
        arbitre_path:    T.nilable(Pathname),
        shellcheck_path: T.nilable(Pathname),
        out:             T.any(IO, StringIO),
        err:             T.any(IO, StringIO),
      ).returns(T::Boolean)
    }
    def self.run_arbitre!(files, arbitre_path: nil, shellcheck_path: nil, out: $stdout, err: $stderr)
      arbitre_path ||= arbitre
      shellcheck_path ||= shellcheck
      files = github_workflow_files if files.blank?

      tap_configs = files.filter_map do |f|
        tap = Tap.from_path(f)
        next unless tap

        ARBITRE_CONFIGS.map { tap.path/".github"/it }.find(&:exist?)
      end.uniq

      config_file = if tap_configs.one?
        tap_configs.fetch(0)
      else
        HOMEBREW_REPOSITORY/".github/arbitre.yaml"
      end

      # the ignore is to avoid false positives in e.g. actions, homebrew-test-bot
      args = ["--profile", "correctness",
              "--shellcheck", shellcheck_path,
              "--config-file", config_file,
              "--ignore", "image: string; options: string",
              "--ignore", "label .* is unknown"]
      args << "--color" if Tty.color?
      result = run_linter(arbitre_path, args, files, timeout: ARBITRE_TIMEOUT)
      out.print result.stdout
      err.print result.stderr
      result.success?
    end

    sig { returns(T::Array[Pathname]) }
    def self.github_workflow_files
      HOMEBREW_REPOSITORY.glob(".github/workflows/*.yml")
    end

    sig { returns(Pathname) }
    def self.arbitre
      installed = which("arbitre", ORIGINAL_PATHS)
      return installed if installed

      # arbitre is not in homebrew/core; its own repository is the tap.
      executable = HOMEBREW_PREFIX/"bin/arbitre"
      unless executable.executable?
        $stderr.puts "Installing `arbitre` for GitHub Actions checks..."
        Utils::BrewCommand.run! "tap", "jdx/arbitre", "https://github.com/jdx/arbitre"
        Utils::BrewCommand.run! "install", "--cask", "jdx/arbitre/arbitre"
      end
      executable
    end
  end
end
