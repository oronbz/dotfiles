--- sourcekit-lsp setup for Xcode projects and Swift packages without a buildServer.json.
--- Packages run in SwiftPM mode, aimed at the iOS simulator when the manifest declares iOS.
--- Xcode app targets run on fallback build settings that list every Swift file of the target.
local M = {}

--- URI scheme of documents sourcekit-lsp serves itself, such as generated module interfaces
--- and macro expansions, when the client advertises `workspace/getReferenceDocument`.
M.reference_scheme = "sourcekit-lsp://"

M.capabilities = { experimental = { ["workspace/getReferenceDocument"] = true } }

local function read(path)
    local file = io.open(path, "r")
    if not file then
        return nil
    end
    local content = file:read("*a")
    file:close()
    return content
end

local function run(cmd)
    local result = vim.system(cmd, { text = true }):wait()
    if result.code ~= 0 then
        return {}
    end
    return vim.split(vim.trim(result.stdout), "\n", { trimempty = true })
end

local function sdk_path(sdk)
    return run({ "xcrun", "--sdk", sdk, "--show-sdk-path" })[1]
end

local function nearest(filename, pattern)
    local found = vim.fs.find(function(name)
        return name:match(pattern) ~= nil
    end, { path = vim.fs.dirname(filename), upward = true, limit = 1 })[1]
    return found and vim.fs.dirname(found)
end

--- Root precedence: buildServer.json, nearest Package.swift outside `.build`, Xcode project or
--- workspace, compile_commands.json, git root. The nearest package wins over an enclosing
--- `.xcodeproj` so files in a local package get SwiftPM mode.
---@param bufnr integer
---@param on_dir fun(dir: string?)
function M.root_dir(bufnr, on_dir)
    local filename = vim.api.nvim_buf_get_name(bufnr)
    if vim.startswith(filename, M.reference_scheme) then
        return
    end
    local package = nearest(filename, "^Package%.swift$")
    if package and package:find("/%.build/") then
        package = nil
    end
    on_dir(
        nearest(filename, "^buildServer%.json$")
            or package
            or nearest(filename, "%.xcodeproj$")
            or nearest(filename, "%.xcworkspace$")
            or nearest(filename, "^compile_commands%.json$")
            or vim.fs.root(filename, ".git")
    )
end

--- The iOS deployment version in a manifest's `.iOS(.v17_4)` or `.iOS("17.4")`, as "17.4".
---@param manifest string
---@return string?
local function ios_version(manifest)
    local major, minor = manifest:match("%.iOS%(%s*%.v(%d+)_?(%d*)")
    if not major then
        major, minor = manifest:match('%.iOS%(%s*"(%d+)%.?(%d*)')
    end
    if major then
        return major .. "." .. (minor ~= "" and minor or "0")
    end
end

-- SwiftPM builds for the macOS host by default, where UIKit is missing. Only the triple is set:
-- an `-sdk` flag would also reach host-built macros and plugins and break them.
local function package_options(root)
    local manifest = read(root .. "/Package.swift") or ""
    local version = ios_version(manifest)
    if not version then
        return {}
    end
    return { swiftPM = { triple = "arm64-apple-ios" .. version .. "-simulator" } }
end

--- SDK, products folder and target triple of the first `.xcodeproj` in `root`, read from its
--- build settings. Anything that isn't an iOS project is treated as macOS.
---@return { sdk: string, products: string, target: string }
local function project_platform(root)
    local project = vim.fn.glob(root .. "/*.xcodeproj", false, true)[1]
    local pbxproj = project and read(project .. "/project.pbxproj") or ""
    local ios = pbxproj:match("IPHONEOS_DEPLOYMENT_TARGET = ([%d%.]+);")
    if pbxproj:find("SDKROOT = iphoneos;") and ios then
        return {
            sdk = "iphonesimulator",
            products = "Debug-iphonesimulator",
            target = "arm64-apple-ios" .. ios .. "-simulator",
        }
    end
    local macos = pbxproj:match("MACOSX_DEPLOYMENT_TARGET = ([%d%.]+);") or "14.0"
    return { sdk = "macosx", products = "Debug", target = "arm64-apple-macos" .. macos }
end

--- The most recently built DerivedData folder of the project in `project_dir`.
-- Xcode names DerivedData folders by a hash of the project path, so each worktree has its own
-- and the only link back to the project is `WorkspacePath` in the folder's info.plist.
---@return string?
local function derived_data(project_dir)
    local base = vim.fn.expand("~/Library/Developer/Xcode/DerivedData")
    local best, newest
    for name, kind in vim.fs.dir(base) do
        local plist = kind == "directory" and read(base .. "/" .. name .. "/info.plist")
        local workspace = plist and plist:match("<key>WorkspacePath</key>%s*<string>(.-)</string>")
        if workspace and vim.fs.dirname(workspace) == project_dir then
            local stat = vim.uv.fs_stat(base .. "/" .. name .. "/Build/Products")
            if stat and (not newest or stat.mtime.sec > newest) then
                best, newest = base .. "/" .. name, stat.mtime.sec
            end
        end
    end
    return best
end

--- The same directory as `root` inside the main checkout when `root` is in a linked worktree,
--- otherwise nil.
---@return string?
local function main_checkout_dir(root)
    local toplevel = run({ "git", "-C", root, "rev-parse", "--show-toplevel" })[1]
    local common = run({ "git", "-C", root, "rev-parse", "--path-format=absolute", "--git-common-dir" })[1]
    if not toplevel or not common then
        return nil
    end
    local main = vim.fs.dirname(common)
    if main == toplevel then
        return nil
    end
    return main .. root:sub(#toplevel + 1)
end

--- Absolute paths of the tracked and untracked Swift files under `root`, minus those inside a
--- nested Swift package, which is its own module and arrives as a built `.swiftmodule`.
---@return string[]
local function module_sources(root)
    local packages = {}
    for _, manifest in ipairs(run({ "git", "-C", root, "ls-files", "-co", "--exclude-standard", "--", "*Package.swift" })) do
        local dir = vim.fs.dirname(manifest)
        if dir ~= "." then
            table.insert(packages, dir .. "/")
        end
    end
    local sources = {}
    for _, path in ipairs(run({ "git", "-C", root, "ls-files", "-co", "--exclude-standard", "--", "*.swift" })) do
        local in_package = vim.iter(packages):any(function(dir)
            return vim.startswith(path, dir)
        end)
        if not in_package then
            table.insert(sources, root .. "/" .. path)
        end
    end
    return sources
end

-- With no build system, sourcekit-lsp compiles each file alone with its fallback flags, so the
-- target's other files are passed as extra inputs to make cross-file lookups resolve. The list is
-- fixed when the server starts: a new file needs :LspRestart.
local function project_options(root)
    local platform = project_platform(root)
    local flags = { "-target", platform.target }
    local derived = derived_data(root)
    if not derived then
        local main = main_checkout_dir(root)
        derived = main and derived_data(main)
    end
    if derived then
        local products = derived .. "/Build/Products/" .. platform.products
        vim.list_extend(flags, { "-I", products, "-F", products, "-F", products .. "/PackageFrameworks" })
    end
    return {
        fallbackBuildSystem = {
            sdk = sdk_path(platform.sdk),
            swiftCompilerFlags = vim.list_extend(flags, module_sources(root)),
        },
    }
end

--- Adds package or project options to the initialize request's initializationOptions.
--- Leaves the request alone when the root has a buildServer.json.
---@param params lsp.InitializeParams
---@param config vim.lsp.ClientConfig
function M.before_init(params, config)
    local root = config.root_dir
    if not root or vim.uv.fs_stat(root .. "/buildServer.json") then
        return
    end
    local options
    if vim.uv.fs_stat(root .. "/Package.swift") then
        options = package_options(root)
    elseif #vim.fn.glob(root .. "/*.xcodeproj", false, true) > 0 then
        options = project_options(root)
    else
        return
    end
    params.initializationOptions = vim.tbl_deep_extend("force", params.initializationOptions or {}, options)
end

local function buffer_named(name)
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_get_name(buf) == name then
            return buf
        end
    end
end

--- The sourcekit client that produced `uri`: the one attached to the document named in its
--- `buildSettingsFrom` query, which may itself be a reference document.
---@return vim.lsp.Client?
local function reference_client(uri)
    local source = uri:match("buildSettingsFrom=([^&]+)")
    if source then
        source = vim.uri_decode(source)
        local name = vim.startswith(source, "file://") and vim.uri_to_fname(source) or source
        local buf = buffer_named(name)
        local client = buf and vim.lsp.get_clients({ bufnr = buf, name = "sourcekit" })[1]
        if client then
            return client
        end
        for _, candidate in ipairs(vim.lsp.get_clients({ name = "sourcekit" })) do
            if candidate.root_dir and vim.startswith(name, candidate.root_dir .. "/") then
                return candidate
            end
        end
    end
    return vim.lsp.get_clients({ name = "sourcekit" })[1]
end

--- Fills a `sourcekit-lsp://` buffer with the document's content and attaches the client that
--- produced it, so go-to-definition and hover keep working inside it.
---@param args vim.api.keyset.create_autocmd.callback_args
function M.read_reference_document(args)
    local buf, uri = args.buf, args.match
    local client = reference_client(uri)
    local response = client and client:request_sync("workspace/getReferenceDocument", { uri = uri }, 30000, buf)
    local content = response and response.result and response.result.content
    if not content then
        vim.notify("sourcekit-lsp could not open " .. uri, vim.log.levels.WARN)
        return
    end
    vim.bo[buf].buftype = "nofile"
    vim.bo[buf].swapfile = false
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(content, "\n", { plain = true }))
    vim.bo[buf].modifiable = false
    vim.bo[buf].readonly = true
    -- sourcekit-lsp fails documentHighlight in reference documents, which Snacks words sends on every cursor move.
    vim.b[buf].snacks_words = false
    vim.bo[buf].filetype = "swift"
    vim.lsp.buf_attach_client(buf, client.id)
end

return M
