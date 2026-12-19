local wezterm = require("wezterm")
local path = assert(os.getenv("CMDPAL_WEZTERM_CONFIG"))
local dir = path:match("^(.*)[/\\]")
wezterm.config_file = path
wezterm.config_dir = dir
package.path = dir .. "/?.lua;" .. dir .. "/?/init.lua;" .. package.path
local config = dofile(path)
local profiles = {}

-- Export only the fields used by 'wezterm start'. Domain callbacks stay in Lua.
for _, entry in ipairs(config.launch_menu or {}) do
  local domain = type(entry.domain) == "table" and entry.domain.DomainName or nil
  local args = entry.args and #entry.args > 0 and entry.args or nil
  table.insert(profiles, {
    label = entry.label or domain or (args and args[1]) or "Default",
    domain = domain,
    args = args,
    cwd = entry.cwd,
    unsupported = (type(entry.domain) == "table" and not domain) or (entry.set_environment_variables and next(entry.set_environment_variables) ~= nil) or false,
  })
end

if #profiles == 0 then
  for _, key in ipairs({ "wsl_domains", "exec_domains", "ssh_domains", "unix_domains", "tls_clients" }) do
    for _, domain in ipairs(config[key] or {}) do
      table.insert(profiles, { label = domain.name, domain = domain.name })
    end
  end
end

-- A dedicated line on stdout avoids writing program arguments to logs or disk.
local json = #profiles > 0 and wezterm.json_encode(profiles) or "[]"
io.stdout:write("\nCMDPAL_WEZTERM=", json, "\n")
io.stdout:flush()
return config
