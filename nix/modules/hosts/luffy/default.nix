# luffy — MacBook Pro (work): full mac workstation with autossh DB tunnels.
{
  inputs,
  self,
  ...
}: {
  flake.darwinConfigurations.luffy = inputs.darwin.lib.darwinSystem {
    system = "aarch64-darwin";

    modules = with self.modules.darwin; [
      macbook
      twodb-runner
      two-runner
      twodb-worker

      ./_auto-ssh.nix

      (
        {
          config,
          pkgs,
          ...
        }: {
          hostname = "luffy";

          # Browser MCP on two-runner-2. Experimental on macOS: Helium runs
          # in the logged-in GUI session and Screen Sharing provides takeover.
          services.two-runner.browsers = {
            enable = true;
            browserPackage = inputs.helium.packages.${pkgs.stdenv.hostPlatform.system}.helium;
          };

          environment.variables = {
            OLLAMA_HOST = "192.168.2.5";
            OPENCODE_DISABLE_CLAUDE_CODE = "1";
          };

          environment.systemPackages = with pkgs; [
            codecov-cli
            # Linear CLI (schpet/linear-cli, Rust) — not in nixpkgs, consumed
            # from its own flake; see inputs.linear-cli in flake.nix.
            inputs.linear-cli.packages.${pkgs.stdenv.hostPlatform.system}.linear
          ];

          home-manager.users.${config.username} = {...}: {
            age.identityPaths = ["/Users/reezpatel/.ssh/id_ed25519"];
            age.secrets.private-func.file = ../../../../secerts/private-func.age;
          };

          homebrew.casks = [
            "1password"
            "deskflow"
            "postman"
          ];

          homebrew.taps = [
            "deskflow/homebrew-tap"
          ];
        }
      )
    ];
  };
}
