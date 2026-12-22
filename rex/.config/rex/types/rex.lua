---@meta
-- Type definitions for Rex's Lua API, for lua-language-server.
-- Source: https://www.superlogical.com/rex/docs/reference/lua

---@alias rex.ArgType "string"|"number"|"integer"|"boolean"|"object"|"array"|"any"|"string?"|"number?"|"integer?"|"boolean?"|"object?"|"array?"|"any?"
---@alias rex.Origin "key"|"palette"|"api"|"script"|"cli"|"event"|"timer"
---@alias rex.Icon "document"|"folder"|"branch"|"terminal"|"code"|"server"|"database"|"package"|"globe"|"link"|"person"|"tag"|"clock"|"star"|"gear"|"plus"
---@alias rex.NoAnswer "cancelled"|"timeout"|"no_client"|"unsupported"|"busy"|"failed"
---@alias rex.LogLevel "debug"|"info"|"warn"|"error"
---@alias rex.Rect number[] [x, y, w, h] as fractions of the window

---@class rex.Context
---@field session_id? string
---@field block_id? string
---@field client_id? string
---@field origin? rex.Origin
---@field server? string

---@class rex.KeyEvent
---@field keybinding string
---@field prefix? string[]

---@class rex.ActionSpec
---@field name string Lowercase letters, digits and underscores.
---@field title string Shown in the command palette.
---@field run fun(ctx: rex.Context, args: table): any
---@field description? string
---@field category? string Palette group. Defaults to "Actions".
---@field keywords? string Extra words for search.
---@field args? table<string, rex.ArgType>|table Argument types, or a JSON Schema.
---@field repeats? boolean Run again while the key is held.

---@class rex.Binding
---@field key string
---@field mode? string
---@field action? string
---@field fn? function
---@field args? table
---@field source string

---@class rex.UIInputSpec
---@field title string
---@field placeholder? string
---@field value? string
---@field confirm? string
---@field timeout? number Seconds, default 300, at most 3600.

---@class rex.PickItem
---@field id string
---@field title? string
---@field subtitle? string
---@field icon? rex.Icon
---@field detail? string
---@field selected? boolean

---@class rex.UIPickSpec: rex.UIInputSpec
---@field items (rex.PickItem|string)[]
---@field multiple? boolean
---@field allow_other? boolean

---@class rex.TerminalOptions
---@field command? string[]
---@field shell? string "none" starts `command` directly.
---@field cwd? string
---@field initial_input? string
---@field exit? { on_completion: boolean }

---@class rex.LayoutBlockSpec
---@field flavor string Such as "com.superlogical.terminal.shell".
---@field label? string
---@field options? rex.TerminalOptions|table

---@class rex.Layout

---@class rex.ExecOpts
---@field cwd? string
---@field env? table<string, string|false>
---@field clear_env? boolean
---@field stdin? string|boolean
---@field timeout? number
---@field stdout? false|fun(chunk: string)
---@field stderr? false|fun(chunk: string)
---@field text? boolean
---@field detach? boolean Only for rex.exec.start.

---@class rex.ExecResult
---@field code integer
---@field signal? string
---@field stdout string
---@field stderr string
---@field timed_out boolean
---@field ok boolean

---@class rex.ExecHandle
---@field pid integer
local ExecHandle = {}
---@param seconds? number
---@return rex.ExecResult|nil, string?
function ExecHandle:wait(seconds) end
---@param data string
---@return boolean|nil, string?
function ExecHandle:write(data) end
function ExecHandle:close_stdin() end
---@param signal? string|integer
function ExecHandle:kill(signal) end
---@return boolean
function ExecHandle:running() end

---@class rex.SessionExecOpts
---@field cwd? string
---@field block? string|rex.BlockHandle
---@field env? table<string, string|false>
---@field interactive? boolean
---@field timeout? number
---@field max_bytes? integer

---@class rex.SessionExecResult
---@field code integer
---@field output string
---@field timed_out boolean
---@field truncated boolean
---@field ok boolean

---@class rex.Exec
---@overload fun(argv: string[], opts?: rex.ExecOpts): rex.ExecResult|nil, string?
local Exec = {}
---@param argv string[]
---@param opts? rex.ExecOpts
---@return rex.ExecHandle|nil, string?
function Exec.start(argv, opts) end
--- The login shell's PATH.
---@return string|nil, string?
function Exec.login_path() end
---@param argv string[]
---@param opts? rex.SessionExecOpts
---@return rex.SessionExecResult|nil, string?
function Exec.session(argv, opts) end

---@class rex.Timer
local Timer = {}
function Timer:cancel() end
---@return boolean
function Timer:active() end

---@class rex.BlockHandle
---@field id string
---@field session_id string
---@field [string] fun(self: rex.BlockHandle, args?: table): table|nil, string?
local BlockHandle = {}
---@param args? table
function BlockHandle:close(args) end
---@param ev table
---@return boolean
function BlockHandle:event(ev) end
---@param name string
---@param args? table
---@return table|nil, string?
function BlockHandle:call(name, args) end

---@class rex.Block
---@overload fun(target?: string, creator?: string): rex.BlockHandle|nil, string?
local Block = {}
--- Calls a block method; `block_id` defaults to the current block.
---@param creator string Such as "com.superlogical.terminal".
---@param method string
---@param args? table
---@return table|nil, string?
function Block.call(creator, method, args) end

---@alias rex.SessionMethod fun(args?: table): table|nil, string?

---@class rex.NewLayerArgs
---@field bounds rex.Rect|{ x: number, y: number, w: number, h: number }
---@field layout rex.Layout|table
---@field focus? boolean
---@field window_id? string
---@field session_id? string
---@field idempotency_key? string

---@class rex.Session
---@field [string] rex.SessionMethod
---@field view rex.SessionMethod Windows, layers, layouts and blocks.
---@field list_blocks rex.SessionMethod
---@field list_clients rex.SessionMethod
---@field describe_block rex.SessionMethod
---@field new_window rex.SessionMethod
---@field new_split rex.SessionMethod
---@field new_block rex.SessionMethod
---@field new_layer fun(args: rex.NewLayerArgs): table|nil, string?
---@field close_window rex.SessionMethod
---@field close_layer fun(args: { layer_id: string, session_id?: string }): table|nil, string?
---@field move_block rex.SessionMethod
---@field swap_blocks rex.SessionMethod
---@field detach_block rex.SessionMethod
---@field float_block rex.SessionMethod
---@field zoom_block rex.SessionMethod
---@field resize_pane rex.SessionMethod
---@field resize_layer rex.SessionMethod
---@field set_layer_state rex.SessionMethod
---@field raise_layer rex.SessionMethod
---@field lower_layer rex.SessionMethod
---@field move_window rex.SessionMethod
---@field focus_block rex.SessionMethod
---@field focus_window rex.SessionMethod
---@field focus_direction rex.SessionMethod
---@field focus_next_pane rex.SessionMethod
---@field focus_previous_pane rex.SessionMethod
---@field focus_next_window rex.SessionMethod
---@field focus_previous_window rex.SessionMethod
---@field set_label fun(args: { label: string, session_id?: string }): table|nil, string?
---@field set_window_label fun(args: { window_id: string, label: string, session_id?: string }): table|nil, string?
---@field set_block_label fun(args: { block_id: string|rex.BlockHandle, label: string, session_id?: string }): table|nil, string?
---@field own_block rex.SessionMethod
---@field disown_block rex.SessionMethod
---@field attach rex.SessionMethod
---@field detach rex.SessionMethod
---@field help rex.SessionMethod

---@class rex.Client
---@field [string] rex.SessionMethod
---@field perform fun(args: { action: string, args?: table, client_id?: string }): table|nil, string?
---@field set_label fun(args: { label: string }): table|nil, string?
local Client = {}
--- Asks the client to perform one of its own actions, such as "pane.zoom".
---@param name string
---@param args? table
function Client.queue(name, args) end

---@class rex.UI
local UI = {}
---@param spec rex.UIInputSpec
---@return string|nil, rex.NoAnswer?, string?
function UI.input(spec) end
---@param spec rex.UIPickSpec
---@return string|string[]|{ text: string }|nil, rex.NoAnswer?, string?
function UI.pick(spec) end

---@class rex.LayoutBuilder
local LayoutBuilder = {}
---@param spec rex.LayoutBlockSpec
---@return rex.Layout
function LayoutBuilder.block(spec) end
---@param ratio number Share given to `a`, 0 to 1.
---@param a rex.Layout
---@param b rex.Layout
---@return rex.Layout
function LayoutBuilder.horizontal(ratio, a, b) end
---@param ratio number
---@param a rex.Layout
---@param b rex.Layout
---@return rex.Layout
function LayoutBuilder.vertical(ratio, a, b) end

---@class rex.Matcher
---@overload fun(opts?: { prefix?: string }): rex.Matcher

---@class rex.Match
---@field uuid rex.Matcher
---@field id rex.Matcher
---@field name rex.Matcher
---@field any rex.Matcher
---@field under fun(dir: string): rex.Matcher

---@class rex.JSON
local JSON = {}
---@param value any
---@param opts? { indent?: boolean }
---@return string|nil, string?
function JSON.encode(value, opts) end
---@param text string
---@return any, string?
function JSON.decode(text) end

---@class rex.HostSpec
---@field label string
---@field endpoints? string[]
---@field endpoint? string
---@field id? string
---@field icon? string

---@class rex.Server
---@field session rex.Session
---@field block rex.Block
---@field call fun(method: string, args?: table): table|nil, string?

---@class rex
---@field session rex.Session
---@field client rex.Client
---@field block rex.Block
---@field exec rex.Exec
---@field ui rex.UI
---@field layout rex.LayoutBuilder
---@field match rex.Match
---@field json rex.JSON
---@field args table Script arguments (`rex do` only).
---@field session_id? string Script's session (`rex do` only).
---@field block_id? string Script's block (`rex do` only).
rex = {}

--- Binds a key (or a `>` sequence, optionally `mode/`-prefixed) to an action or a function.
---@param key string
---@param action string|fun(ctx: rex.Context, ev: rex.KeyEvent): boolean?
---@param args? table
function rex.bind(key, action, args) end

---@param key string|rex.Binding|{ mode: string }
---@param target? string|function
---@return integer
function rex.unbind(key, target) end

---@param name string
---@param options? { exclusive?: boolean }
function rex.mode(name, options) end

---@param filter? { key?: string, mode?: string, action?: string }
---@return rex.Binding[]
function rex.bindings(filter) end

---@return { name: string, exclusive: boolean, source: string }[]
function rex.modes() end

---@param spec rex.ActionSpec
function rex.action(spec) end

---@param name string
---@param args? table
---@return any, string?
function rex.invoke(name, args) end

--- Calls any server method by its full name. Fills in no IDs.
---@param method string
---@param args? table
---@return table|nil, string?
function rex.call(method, args) end

--- Calls `fn(ctx, ev)` on each `event` (`rex do` scripts only).
---@param event string
---@param fn fun(ctx: rex.Context, ev: table)
function rex.on(event, fn) end

---@param event string
---@param filter? table|fun(ev: table, ctx: rex.Context): boolean
---@param timeout? number
---@return table|nil, rex.Context|string
function rex.wait(event, filter, timeout) end

---@param seconds number
function rex.sleep(seconds) end

---@param code? integer
function rex.stop(code) end

---@param spec rex.HostSpec
function rex.host(spec) end

---@return string[]
function rex.servers() end

---@param label string
---@return rex.Server
function rex.server(label) end

---@param key string
---@param value boolean|number|string|table
function rex.set(key, value) end

---@param seconds number
---@param fn fun(ctx: rex.Context)
---@return rex.Timer
function rex.after(seconds, fn) end

---@param seconds number
---@param fn fun(ctx: rex.Context)
---@return rex.Timer
function rex.every(seconds, fn) end

---@overload fun(message: string)
---@param level rex.LogLevel
---@param message string
function rex.log(level, message) end
