---
title: "Nix language essentials"
weight: 30
menu:
  main:
    weight: 30
aliases: ["/nix-language.html"]
---

```nix
# Attribute set
{ key = "value"; nested = { a = 1; }; }

# List
[ "one" "two" "three" ]

# with expression (bring attrs into scope)
environment.systemPackages = with pkgs; [ git vim tmux ];

# String interpolation
home = "${host.homeDir}/Downloads";

# rec — self-referencing attrset
rec { username = "me"; homeDir = "/Users/${username}"; }

# inherit — shorthand for x = x
specialArgs = { inherit inputs; };

# Function with destructured attrset argument
{ pkgs, lib, ... }:
{
  # module body
}

# Unused arguments
_: { }
```

## Module system

- Modules are functions that return attribute sets of option values
- Multiple modules setting the same **list** option are **merged** (e.g., `environment.systemPackages`)
- Multiple modules setting the same **scalar** option will **conflict**
- Use `lib.mkForce` to override, `lib.mkDefault` for low-priority defaults
- Use `lib.mkIf <condition> { ... }` for conditional configuration
