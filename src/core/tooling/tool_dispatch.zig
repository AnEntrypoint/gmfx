const std = @import("std");
const observation = @import("../agent/runtime/observation.zig");
const testing_allocator = @import("../shared/testing_allocator.zig");
const skill_contract = @import("../skills/skill_contract.zig");
const command_admission = @import("../permissions/command_admission.zig");
const core_permissions = @import("../permissions/permissions.zig");
const plan_mode = @import("../permissions/plan_mode.zig");
const core_types = @import("../shared/types.zig");
const debug_trace = @import("../shared/debug_trace.zig");
const command_environment = @import("../execution/command_environment.zig");
const file_mutation_contract = @import("file_mutation_contract.zig");
const file_mutation = @import("file_mutation.zig");
const io_mod = @import("../shared/io.zig");
const message = @import("../shared/message.zig");
const mod_registry = @import("../mods/registry.zig");
const permission_gate = @import("../permissions/permission_gate.zig");
const change_tracker = @import("../workspace/change_tracker.zig");
const read_tracker_mod = @import("../workspace/read_tracker.zig");
const session_child_store = @import("../session/session_child_store.zig");
const command_replay_store = @import("../session/command_replay_store.zig");
const command_runner = @import("../execution/command_runner.zig");
const managed_execution = @import("../execution/managed_execution.zig");
const subagent_tool_provider = @import("../subagent/tool_provider.zig");
const tower_spawn = @import("../tower/spawn.zig");
const bash_guard = @import("../tower/bash_guard.zig");
const tower_paths = @import("../tower/paths.zig");
const tower_store = @import("../tower/store.zig");
const text_utils = @import("../shared/text_utils.zig");
const web_fetch_runtime = @import("web_fetch_runtime.zig");
const web_fetch_artifacts = @import("../session/web_fetch_artifacts.zig");
const model_tool_schema = @import("model_tool_schema.zig");
const host = @import("../hosts/host.zig");
const tool_result_errors = @import("tool_result_errors.zig");
const tool_result_limits = @import("tool_result_limits.zig");
const tool_mcp_runtime = @import("tool_mcp_runtime.zig");
const mcp_call_capability = @import("mcp_call_capability.zig");
const web_search_contract = @import("web_search_contract.zig");
const context_limits = @import("../config/context_limits.zig");
const workspace_access = @import("../workspace/workspace_access.zig");
const terminal_client_runtime = @import("../terminal/client.zig");
const terminal_contracts = @import("../terminal/contracts.zig");
const tool_args = @import("tool_args.zig");
const result_commit = @import("result_commit.zig");
const todo_list = @import("../todo/todo_list.zig");
const goal_state = @import("../goal/state.zig");
const cron_runtime = @import("../cron/runtime.zig");
const goal_tools = @import("../../tools/goal/goal.zig");

const Allocator = std.mem.Allocator;

pub const default_ignored_list_entries = [_][]const u8{
    ".git",
    ".zig-cache",
    "zig-out",
    "node_modules",
    ".next",
    "dist",
    "build",
    "coverage",
};
pub const default_max_list_entries: usize = 100;
pub const default_max_read_file_bytes: usize = 50 * 1024;
pub const default_max_read_file_lines: usize = 400;
pub const default_max_read_file_line_len: usize = 2000;

pub const web_search_unavailable_message = "WebSearch is unavailable: no local runtime with a configured Gateway transport policy is installed";
pub const terminal_unavailable_message =
    "{\"error\":{\"tool\":\"shell\",\"code\":\"unsupported_host\",\"retryable\":false}}";
const terminal_saved_session_required_message =
    "TTY shell actions require a saved gm session.";
const terminal_saved_session_required_suggestion =
    "Use shell.run with tty=false, or rerun without --no-save.";

pub const ToolCapabilities = struct {
    web_search_runtime_ready: bool = false,
    notify_user_ready: bool = false,
    wait_for_enabled: bool = true,
    terminal: host.TerminalSupport = .unsupported,

    pub fn for_host(host_capabilities: host.Capabilities) ToolCapabilities {
        return .{ .terminal = host_capabilities.terminal };
    }

    pub fn terminalAvailable(self: ToolCapabilities) bool {
        return self.terminal.isSupported();
    }
};

pub const WebSearchProgressFn = *const fn (*anyopaque, []const u8, core_types.WebSearchProgress) void;
pub const WebFetchProgressFn = *const fn (*anyopaque, []const u8, core_types.WebFetchProgress) void;

pub const WebSearchBackendFn = *const fn (
    *anyopaque,
    DispatchContext,
    web_search_contract.Request,
) anyerror!web_search_contract.ExecutionOutput;

pub const WebSearchBackend = struct {
    ctx: *anyopaque,
    execute_fn: WebSearchBackendFn,

    pub fn execute(
        self: WebSearchBackend,
        ctx: DispatchContext,
        request: web_search_contract.Request,
    ) !web_search_contract.ExecutionOutput {
        return self.execute_fn(self.ctx, ctx, request);
    }
};

pub const VisionProviderFn = *const fn (
    ?*anyopaque,
    DispatchContext,
    ToolInput,
) DispatchError!ToolResult;

pub const VisionProvider = struct {
    ctx: ?*anyopaque = null,
    execute_fn: VisionProviderFn,

    pub fn execute(
        self: VisionProvider,
        ctx: DispatchContext,
        input: ToolInput,
    ) DispatchError!ToolResult {
        return self.execute_fn(self.ctx, ctx, input);
    }
};

pub const BrowserProviderFn = *const fn (
    ?*anyopaque,
    DispatchContext,
    ToolInput,
) DispatchError!ToolResult;

pub const BrowserProvider = struct {
    ctx: ?*anyopaque = null,
    execute_fn: BrowserProviderFn,

    pub fn execute(
        self: BrowserProvider,
        ctx: DispatchContext,
        input: ToolInput,
    ) DispatchError!ToolResult {
        return self.execute_fn(self.ctx, ctx, input);
    }
};

pub const SelectedDynamicToolSinkFn = *const fn (
    ?*anyopaque,
    []const u8,
    []const u8,
    ?tool_mcp_runtime.Binding,
) error{OutOfMemory}!void;

pub const ContextNoticeSinkFn = *const fn (?*anyopaque, []const u8) error{OutOfMemory}!void;

pub const ToolInput = struct {
    ptr: *anyopaque,
    deinit_fn: *const fn (ptr: *anyopaque, alloc: Allocator) void,

    pub fn as(self: ToolInput, comptime T: type) *T {
        return @ptrCast(@alignCast(self.ptr));
    }

    pub fn deinit(self: ToolInput, alloc: Allocator) void {
        self.deinit_fn(self.ptr, alloc);
    }
};

pub const ToolResult = union(enum) {
    success: []u8,
    failure: []u8,
    rich: struct { text: []u8, images: []core_types.ToolImage, is_error: bool = false },

    pub fn deinit(self: ToolResult, alloc: Allocator) void {
        switch (self) {
            .success => |body| alloc.free(body),
            .failure => |body| alloc.free(body),
            .rich => |content| {
                alloc.free(content.text);
                core_types.freeToolImages(alloc, content.images);
            },
        }
    }

    pub fn intoAuthorized(self: ToolResult) AuthorizedDispatchResult {
        return switch (self) {
            .success => |body| .{ .status = .success, .body = body },
            .failure => |body| .{ .status = .failure, .body = body },
            .rich => |content| .{ .status = if (content.is_error) .failure else .success, .body = content.text, .images = content.images },
        };
    }
};

pub const ModelContentKind = enum { ordinary, complete_skill };

pub const HostToolProviderFn = *const fn (
    *anyopaque,
    Allocator,
    []const u8,
    []const u8,
    []const u8,
    usize,
    ?*std.atomic.Value(bool),
) DispatchError!ToolResult;

pub const HostToolProvider = struct {
    context: *anyopaque,
    call_fn: HostToolProviderFn,

    pub fn call(
        self: HostToolProvider,
        alloc: Allocator,
        name: []const u8,
        call_id: []const u8,
        arguments_json: []const u8,
        max_result_bytes: usize,
        cancel_flag: ?*std.atomic.Value(bool),
    ) DispatchError!ToolResult {
        return self.call_fn(
            self.context,
            alloc,
            name,
            call_id,
            arguments_json,
            max_result_bytes,
            cancel_flag,
        );
    }
};

pub const DecodeResult = union(enum) {
    input: ToolInput,
    failure: []u8,
};

pub const DispatchError = std.json.ParseError(std.json.Scanner) || error{
    OutOfMemory,
    InvalidToolArguments,
    InvalidPath,
    FileNotFound,
    HomeNotSet,
    PathOutsideWorkspace,
    WorkspaceUnavailable,
    Cancelled,
};

pub const RunCommandRequest = struct {
    command: []const u8,
    resolved_cwd: []const u8,
    environment: command_environment.Environment,
    timeout_ms: u64,
};

pub const RunCommandBackendFn = *const fn (
    ?*anyopaque,
    DispatchContext,
    RunCommandRequest,
) DispatchError!ToolResult;

pub const RunCommandBackend = struct {
    ctx: ?*anyopaque = null,
    execute_fn: RunCommandBackendFn,

    pub fn execute(
        self: RunCommandBackend,
        ctx: DispatchContext,
        request: RunCommandRequest,
    ) DispatchError!ToolResult {
        return self.execute_fn(self.ctx, ctx, request);
    }
};

pub const CommandOutcomeSource = struct {
    context: *anyopaque,
    outcome: *const fn (
        context: *anyopaque,
        arena: Allocator,
        call: message.ToolCall,
        permission_mode: permission_gate.PermissionMode,
    ) anyerror!command_admission.PermissionOutcome,
};

pub const InnerCallStart = union(enum) {
    proceed: []const u8,
    refuse: []const u8,
};

pub const InnerCallReply = struct {
    ok: bool,
    body: []const u8,
    images: []const core_types.ToolImage = &.{},
    command_result_json: ?[]const u8 = null,
    denied: bool = false,
    deferred: bool = false,
    additions: u32 = 0,
    deletions: u32 = 0,
    output_handle: ?[]const u8 = null,
    output_bytes: usize = 0,
    command_process_presentation: ?core_types.CommandProcessPresentation = null,
    notice_pushed: bool = false,
    committed_file_handoff: ?file_mutation.CommittedFileHandoff = null,
};

pub const InnerCallGate = struct {
    context: *anyopaque,
    start_fn: *const fn (context: *anyopaque, arena: Allocator, call: message.ToolCall) anyerror!InnerCallStart,
    authorize_fn: *const fn (context: *anyopaque, arena: Allocator, call: message.ToolCall) anyerror!?[]const u8,
    run_fn: *const fn (context: *anyopaque, arena: Allocator, call: message.ToolCall) anyerror!InnerCallReply,
    finish_fn: *const fn (context: *anyopaque, arena: Allocator, call: message.ToolCall, reply: InnerCallReply) void,
};

pub const DispatchContext = struct {
    allocator: Allocator,
    permission_mode: permission_gate.PermissionMode = .ask,
    plan_mode: ?*plan_mode.State = null,
    permission_decider: ?PermissionDecider = null,
    execution_authority: ?command_admission.ToolExecutionAuthority = null,
    command_outcome: ?CommandOutcomeSource = null,
    inner_call_gate: ?InnerCallGate = null,
    single_verb_bodies: ?*usize = null,
    workspace_root: []const u8 = "",
    approve_inside_workspace: bool = false,
    decision_target_path: ?[]const u8 = null,
    access_scope: ?workspace_access.AccessScope = null,
    ignored_list_entries: []const []const u8 = &default_ignored_list_entries,
    max_list_entries: usize = default_max_list_entries,
    host_fetch_loopback: bool = false,
    max_read_file_bytes: usize = default_max_read_file_bytes,
    max_read_file_lines: usize = default_max_read_file_lines,
    max_read_file_line_len: usize = default_max_read_file_line_len,
    max_tool_result_bytes: usize = tool_result_limits.default_max_tool_result_bytes,
    max_command_output_bytes: usize = tool_result_limits.default_max_tool_result_bytes,
    skills_dir: []const u8 = "",
    skill_locations: ?*const skill_contract.Locations = null,
    resolved_skill: ?*const skill_contract.PreparedSkill = null,
    context_limits: context_limits.Values = .{},
    read_tracker: ?*read_tracker_mod.ReadTracker = null,
    change_tracker: ?*change_tracker.ChangeTracker = null,
    cancel_flag: ?*std.atomic.Value(bool) = null,
    output_chunk_lifecycle_id: ?core_types.ToolLifecycleId = null,
    output_chunk_ctx: ?*anyopaque = null,
    on_output_chunk: ?command_runner.CommandOutputCallback = null,
    command_artifact_dir: ?[]const u8 = null,
    managed_executions: ?*managed_execution.Runtime = null,
    tool_result_dir: ?[]const u8 = null,
    session_child_capability: ?*session_child_store.SessionChildCapability = null,
    ephemeral_command_replay: ?*command_replay_store.EphemeralStore = null,
    todo: ?todo_list.View = null,
    terminal_client: ?*terminal_client_runtime.Runtime = null,
    terminal_owner_session_id: ?[]const u8 = null,
    terminal_transport_role: terminal_contracts.TransportRole = .interactive,
    lifecycle_allocator: Allocator = std.heap.c_allocator,
    scratch_allocator: Allocator = std.heap.c_allocator,
    command_timeout_ms: ?usize = null,
    captured_command_host: command_environment.Host = .native,
    run_command_backend: ?RunCommandBackend = null,
    subagent_provider: ?subagent_tool_provider.Provider = null,
    tower_launch: ?tower_spawn.Launch = null,
    write_root: ?[]const u8 = null,
    vision_provider: ?VisionProvider = null,
    browser_provider: ?BrowserProvider = null,
    host_tool_provider: ?HostToolProvider = null,
    code_mode_registry: ?Registry = null,
    ask_question_ctx: ?*anyopaque = null,
    observer: ?*observation.Observer = null,
    ask_question_batch: ?AskQuestionBatchFn = null,
    tool_capabilities: ToolCapabilities = .{},
    web_fetch_runtime: ?*web_fetch_runtime.Runtime = null,
    web_fetch_artifact_store: ?*web_fetch_artifacts.Store = null,
    web_fetch_artifact_error: ?anyerror = null,
    web_search_backend: ?WebSearchBackend = null,
    tool_call_id: []const u8 = "",
    tool_call_name: []const u8 = "",
    web_search_progress_ctx: ?*anyopaque = null,
    on_web_search_progress: ?WebSearchProgressFn = null,
    web_fetch_progress_ctx: ?*anyopaque = null,
    on_web_fetch_progress: ?WebFetchProgressFn = null,
    mcp_ctx: ?*anyopaque = null,
    mcp_call_tool: ?tool_mcp_runtime.CallToolFn = null,
    mcp_search_tools: ?tool_mcp_runtime.SearchToolsFn = null,
    mcp_read_resource: ?tool_mcp_runtime.ReadResourceFn = null,
    mcp_tool_schema: ?tool_mcp_runtime.ToolSchemaFn = null,
    mcp_list_tools: ?tool_mcp_runtime.ListToolsFn = null,
    admitted_tool_names: ?[]const []const u8 = null,
    mcp_access: tool_mcp_runtime.Access = .unrestricted,
    mcp_input_responder: ?tool_mcp_runtime.InputResponder = null,
    mcp_call_options: tool_mcp_runtime.CallOptions = .{},
    mcp_call_status_sink: ?*?tool_mcp_runtime.CallStatus = null,
    mcp_execution_error_sink: ?*?anyerror = null,
    mcp_call_capability: ?mcp_call_capability.Capability = null,
    mcp_permission_rules: core_types.PermissionRuleSet = .{},
    selected_dynamic_tool_ctx: ?*anyopaque = null,
    on_selected_dynamic_tool: ?SelectedDynamicToolSinkFn = null,
    context_notice_ctx: ?*anyopaque = null,
    on_context_notice: ?ContextNoticeSinkFn = null,
    inner_usage_sink: ?*?core_types.ToolUsage = null,
    web_search_completion_sink: ?*?core_types.WebSearchCompletion = null,
    web_fetch_completion_sink: ?*?core_types.WebFetchCompletion = null,
    tool_result_memory_sink: ?*?core_types.ToolResultMemory = null,
    model_content_kind_sink: ?*ModelContentKind = null,
    command_result_json_sink: ?*?[]const u8 = null,
    committed_file_handoff_sink: ?*?file_mutation.CommittedFileHandoff = null,
    permission_denied_sink: ?*bool = null,
    result_commit_sink: ?*?result_commit.Token = null,
    goal: ?goal_state.View = null,
    cron: ?*cron_runtime.Runtime = null,
    turn_stop_sink: ?*TurnStop = null,
};

pub const TurnStop = struct {
    batch: bool = false,
    turn: bool = false,
};

pub const AskQuestionBatchFn = *const fn (
    ?*anyopaque,
    Allocator,
    []const core_types.QuestionBatchEntry,
) anyerror!?[][]u8;

pub const PermissionDecider = *const fn (*const Tool, ToolInput, DispatchContext) permission_gate.Decision;

pub const DecodeFn = *const fn (DispatchContext, []const u8) DispatchError!DecodeResult;

pub const ValidateFn = *const fn (DispatchContext, ToolInput) DispatchError!?[]u8;

pub const CallFn = *const fn (DispatchContext, ToolInput) DispatchError!ToolResult;

pub const RunCommandCompatibility = struct {
    matches: *const fn ([]const u8) bool,
    execute: *const fn (DispatchContext, []const u8) DispatchError!ToolResult,
};

pub const TakeFileMutationInputFn = *const fn (
    ToolInput,
    Allocator,
) file_mutation_contract.FileMutationInput;

pub const ReadsOnlyFn = *const fn (ToolInput) bool;
pub const PlanReadOnlyFn = *const fn (DispatchContext, ToolInput) bool;

pub const IrreversibleFn = *const fn (ToolInput) bool;

pub const ProviderAdvertisementError = std.mem.Allocator.Error || std.Io.Writer.Error || error{
    InvalidWebSearchBackend,
    ConflictingDomainFilters,
    InvalidGatewayAdvertisement,
};

pub const WriteProviderAdvertisementFn = *const fn (
    std.mem.Allocator,
    *std.Io.Writer,
) ProviderAdvertisementError!void;

pub const LabelArgKind = enum {
    none,
    name,
    path,
    pattern,
    url,
    command,
    description,
    source,
    resource,
    uri,
    action,
    query,
    server,
    selector,
    session_id,
    task_id,
    skill,
};

pub const PermissionTargetKind = core_permissions.PermissionTargetKind;

pub const ExecutorKind = enum {
    glob_files,
    grep_files,
    read_file,
    read_tool_result,
    write_file,
    edit_file,
    web_fetch,
    web_search,
    run_command,
    terminal,
    skill,
    install_skill,
    subagent,
    superagent,
    capability_search,
    select_tools,
    read_mcp_resource,
    ask_user_question,
    todo_list,
    vision,
    browser,
    host,
    task_list,
    wait_for,
    notify_user,
    exit_plan_mode,
    cron_create,
    cron_list,
    cron_delete,
    create_goal,
    get_goal,
    set_goal_budget,
    update_goal,
    tower,
};

pub const ApprovalPolicy = enum {
    standard,
    ask_only,
    auto_deny_on_ask,
};

pub const RuntimeProviderKind = enum {
    none,
    run_command,
    subagent,
    vision,
    browser,
    verb_host,
};

pub const CapturedCommandFn = *const fn (ToolInput) bool;
pub const InferActionFn = *const fn (std.json.ObjectMap) ?[]const u8;
pub const ProcessLocalFn = *const fn (ToolInput) bool;

pub const CallPresentation = struct {
    activity_kind: core_types.ToolActivityKind,
    action_label: []const u8,
    completed_action_label: []const u8,
    label_arg_kind: LabelArgKind,
    label_arg_default: []const u8,
};

pub const PresentationFn = *const fn (std.json.ObjectMap) ?CallPresentation;

pub const Tool = struct {
    name: []const u8,
    description: []const u8,
    model_schema: model_tool_schema.FunctionSchema,
    model_visible: bool = true,
    order_gated: bool = false,
    internal: bool = false,
    write_provider_advertisement_fn: ?WriteProviderAdvertisementFn = null,
    provider_executed: bool = false,
    host_concurrent: bool = false,
    host_idempotent: bool = false,
    executor_kind: ExecutorKind = .read_file,
    activity_kind: core_types.ToolActivityKind = .read,
    requires_approval: bool = false,
    approval_policy: ApprovalPolicy = .standard,
    action_label: []const u8 = "Working",
    completed_action_label: []const u8 = "Completed",
    label_arg_kind: LabelArgKind = .none,
    label_arg_default: []const u8 = "",
    presentation_fn: ?PresentationFn = null,
    permission_target_kind: PermissionTargetKind = .none,
    decode: DecodeFn,
    validate: ?ValidateFn = null,
    call: CallFn,
    runtime_provider: RuntimeProviderKind = .none,
    captured_command_host: command_environment.Host = .native,
    captured_command_action: ?[]const u8 = null,
    captured_command_implicit: bool = false,
    captured_command_fn: ?CapturedCommandFn = null,
    infer_action_fn: ?InferActionFn = null,
    process_local_fn: ?ProcessLocalFn = null,
    cancel_if_requested_after_call: bool = false,
    run_command_compatibility: ?RunCommandCompatibility = null,
    take_file_mutation_input_fn: ?TakeFileMutationInputFn = null,
    prepare_skill_call_fn: ?*const fn (DispatchContext, []const u8) DispatchError!skill_contract.CallPreparation = null,
    reads_only_fn: ReadsOnlyFn,
    plan_read_only_fn: ?PlanReadOnlyFn = null,
    irreversible_fn: IrreversibleFn,
};

pub const Registry = mod_registry.ToolRegistry(Tool);

pub const ProgressLabelKind = enum {
    none,
    started,
    completed,
};

pub fn classifyProgressLabel(registry: Registry, text: []const u8) ProgressLabelKind {
    for (registry.tools) |tool| {
        if (startsWithProgressLabel(text, tool.action_label)) return .started;
        if (startsWithProgressLabel(text, tool.completed_action_label)) return .completed;
    }
    return .none;
}

fn startsWithProgressLabel(text: []const u8, label: []const u8) bool {
    if (!std.mem.startsWith(u8, text, label)) return false;
    if (text.len == label.len) return true;
    return text[label.len] == ' ';
}

pub const RunCommandCompatibilityMatch = struct {
    tool: *const Tool,
    compatibility: RunCommandCompatibility,
};

pub const RunCommandCompatibilityMatchError = error{AmbiguousRunCommandCompatibility};

pub fn matchRunCommandCompatibility(
    registry: Registry,
    command: []const u8,
) RunCommandCompatibilityMatchError!?RunCommandCompatibilityMatch {
    var matched: ?RunCommandCompatibilityMatch = null;
    for (registry.tools) |*tool| {
        const compatibility = tool.run_command_compatibility orelse continue;
        if (!compatibility.matches(command)) continue;
        if (matched != null) return error.AmbiguousRunCommandCompatibility;
        matched = .{
            .tool = tool,
            .compatibility = compatibility,
        };
    }
    return matched;
}

pub fn dispatchRunCommandCompatibility(
    ctx: DispatchContext,
    registry: Registry,
    request: RunCommandRequest,
) (DispatchError || RunCommandCompatibilityMatchError)!?ToolResult {
    if (std.meta.activeTag(request.environment) != .legacy) return null;
    const matched = (try matchRunCommandCompatibility(
        registry,
        request.command,
    )) orelse return null;
    if (std.mem.findAny(u8, request.command, "|;&\n") != null) return null;
    return try matched.compatibility.execute(ctx, request.command);
}

pub fn toolActivityKind(registry: Registry, tool_name: []const u8) core_types.ToolActivityKind {
    return if (registry.lookup(tool_name)) |tool| tool.activity_kind else unregisteredActivityKind(tool_name);
}

fn unregisteredActivityKind(tool_name: []const u8) core_types.ToolActivityKind {
    return if (std.mem.startsWith(u8, tool_name, "mcp_")) .mcp else .command;
}

pub fn staticPresentation(tool: Tool) CallPresentation {
    return .{
        .activity_kind = tool.activity_kind,
        .action_label = tool.action_label,
        .completed_action_label = tool.completed_action_label,
        .label_arg_kind = tool.label_arg_kind,
        .label_arg_default = tool.label_arg_default,
    };
}

pub fn presentationForArgs(tool: Tool, args: std.json.ObjectMap) CallPresentation {
    if (tool.presentation_fn) |resolve| {
        if (resolve(args)) |presentation| return presentation;
    }
    return staticPresentation(tool);
}

pub fn toolCallPresentation(
    alloc: Allocator,
    registry: Registry,
    call: core_types.ToolCall,
) ?CallPresentation {
    const tool = registry.lookup(call.name) orelse return null;
    var scratch_state = std.heap.ArenaAllocator.init(alloc);
    defer scratch_state.deinit();
    const args = tool_args.parseToolArgsObject(
        scratch_state.allocator(),
        call.arguments_json,
    ) catch return staticPresentation(tool.*);
    return presentationForArgs(tool.*, args);
}

pub fn toolActivityKindForCall(
    alloc: Allocator,
    registry: Registry,
    call: core_types.ToolCall,
) core_types.ToolActivityKind {
    const presentation = toolCallPresentation(alloc, registry, call) orelse
        return unregisteredActivityKind(call.name);
    return presentation.activity_kind;
}

pub fn toolLabelValue(tool: Tool, args: std.json.ObjectMap) ?[]const u8 {
    return labelValueForKind(tool.label_arg_kind, args);
}

pub fn presentationLabelValue(presentation: CallPresentation, args: std.json.ObjectMap) ?[]const u8 {
    return labelValueForKind(presentation.label_arg_kind, args);
}

fn labelValueForKind(kind: LabelArgKind, args: std.json.ObjectMap) ?[]const u8 {
    return switch (kind) {
        .none => null,
        .name => optionalStringArg(args, "name"),
        .path => optionalStringArg(args, "path"),
        .pattern => optionalStringArg(args, "pattern"),
        .url => optionalStringArg(args, "url"),
        .command => optionalStringArg(args, "command"),
        .description => optionalStringArg(args, "description"),
        .source => optionalStringArg(args, "source"),
        .resource => optionalStringArg(args, "resource"),
        .uri => optionalStringArg(args, "uri"),
        .action => optionalStringArg(args, "action"),
        .query => optionalStringArg(args, "query"),
        .server => optionalStringArg(args, "server"),
        .selector => optionalStringArg(args, "selector"),
        .session_id => optionalStringArg(args, "session_id"),
        .task_id => optionalStringArg(args, "task_id"),
        .skill => optionalStringArg(args, "skill"),
    };
}

fn optionalStringArg(args: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const value = args.get(key) orelse return null;
    if (value != .string) return null;
    return value.string;
}

pub const ValidationResult = union(enum) {
    not_registered,
    valid,
    failure: []u8,
};

const ValidatedToolCall = union(enum) {
    not_registered,
    failure: []u8,
    input: struct {
        tool: *const Tool,
        value: ToolInput,
    },
};

pub fn validateRegisteredToolCall(ctx: DispatchContext, registry: Registry, call: message.ToolCall) DispatchError!ValidationResult {
    const validated = try decodeAndValidateRegisteredToolCall(ctx, registry, call);
    return switch (validated) {
        .not_registered => .not_registered,
        .failure => |reason| .{ .failure = reason },
        .input => |input| blk: {
            input.value.deinit(ctx.allocator);
            break :blk .valid;
        },
    };
}

fn decodeAndValidateRegisteredToolCall(ctx: DispatchContext, registry: Registry, call: message.ToolCall) DispatchError!ValidatedToolCall {
    const tool = registry.lookup(call.name) orelse return .not_registered;
    return decodeAndValidateToolCall(ctx, tool, call.arguments_json);
}

fn decodeAndValidateToolCall(
    ctx: DispatchContext,
    tool: *const Tool,
    arguments_json: []const u8,
) DispatchError!ValidatedToolCall {
    const decoded = try tool.decode(ctx, arguments_json);
    return switch (decoded) {
        .failure => |reason| .{ .failure = reason },
        .input => |input| blk: {
            errdefer input.deinit(ctx.allocator);
            if (tool.validate) |validate| {
                if (try validate(ctx, input)) |reason| {
                    input.deinit(ctx.allocator);
                    break :blk .{ .failure = reason };
                }
            }
            break :blk .{ .input = .{ .tool = tool, .value = input } };
        },
    };
}

pub const AdmittedToolCall = struct {
    tool: *const Tool,
    input: ToolInput,
    context: DispatchContext,
    permission_decision: permission_gate.Decision,

    pub fn deinit(self: AdmittedToolCall) void {
        var permission_decision = self.permission_decision;
        permission_decision.deinit(self.context.allocator);
        self.input.deinit(self.context.allocator);
    }
};

pub const AdmissionResult = union(enum) {
    not_registered,
    failure: []u8,
    admitted: AdmittedToolCall,
};

fn planModeAdmissionFailure(ctx: DispatchContext, tool: *const Tool, input: ToolInput, arguments_json: []const u8) DispatchError!?[]u8 {
    const state = ctx.plan_mode orelse return null;
    if (!state.isActive()) return null;
    if (tool.runtime_provider == .verb_host) return null;
    if (tool.executor_kind == .exit_plan_mode) {
        if (ctx.permission_decider != null) return null;
        return try ctx.allocator.dupe(u8, plan_mode.exit_requires_prompt_message);
    }
    if (tool.reads_only_fn(input)) return null;
    if (tool.plan_read_only_fn) |planReadOnly| {
        if (planReadOnly(ctx, input)) return null;
    }
    if (plan_mode.callWritesPlanFile(ctx.allocator, tool.name, arguments_json, ctx.workspace_root)) return null;
    return try plan_mode.toolRefusal(ctx.allocator, tool.name, ctx.workspace_root);
}

pub fn callIsReadOnly(alloc: Allocator, tool: *const Tool, args_json: []const u8) bool {
    const decoded = tool.decode(.{ .allocator = alloc, .tool_call_name = tool.name }, args_json) catch return false;
    return switch (decoded) {
        .failure => |failure_text| blk: {
            alloc.free(failure_text);
            break :blk false;
        },
        .input => |input| blk: {
            defer input.deinit(alloc);
            break :blk tool.reads_only_fn(input);
        },
    };
}

pub fn callIsPlanReadOnly(alloc: Allocator, tool: *const Tool, args_json: []const u8, workspace_root: []const u8) bool {
    const decoded = tool.decode(.{ .allocator = alloc, .tool_call_name = tool.name }, args_json) catch return false;
    return switch (decoded) {
        .failure => |failure_text| blk: {
            alloc.free(failure_text);
            break :blk false;
        },
        .input => |input| blk: {
            defer input.deinit(alloc);
            if (tool.reads_only_fn(input)) break :blk true;
            const planReadOnly = tool.plan_read_only_fn orelse break :blk false;
            break :blk planReadOnly(.{ .allocator = alloc, .workspace_root = workspace_root }, input);
        },
    };
}

fn argumentPathOwned(alloc: Allocator, arguments_json: []const u8) ?[]u8 {
    var parsed = std.json.parseFromSlice(std.json.Value, alloc, arguments_json, .{}) catch return null;
    defer parsed.deinit();
    if (parsed.value != .object) return null;
    const value = parsed.value.object.get("path") orelse return null;
    if (value != .string) return null;
    return alloc.dupe(u8, value.string) catch null;
}

pub fn admitToolCall(ctx: DispatchContext, registry: Registry, call: message.ToolCall) DispatchError!AdmissionResult {
    var call_ctx = ctx;
    const validated = try decodeAndValidateRegisteredToolCall(call_ctx, registry, call);
    switch (validated) {
        .not_registered => return .not_registered,
        .failure => |reason| return .{ .failure = reason },
        .input => |input| {
            var input_transferred = false;
            defer if (!input_transferred) input.value.deinit(call_ctx.allocator);

            if (try localToolAvailabilityFailure(call_ctx, input.tool, input.value)) |reason| {
                return .{ .failure = reason };
            }

            if (try planModeAdmissionFailure(call_ctx, input.tool, input.value, call.arguments_json)) |reason| {
                return .{ .failure = reason };
            }

            const decision_path = argumentPathOwned(call_ctx.allocator, call.arguments_json);
            defer if (decision_path) |owned| call_ctx.allocator.free(owned);
            call_ctx.decision_target_path = decision_path;
            var decision = permission_gate.decideOrdinary(input.tool, input.value, call_ctx);
            call_ctx.decision_target_path = null;
            var decision_transferred = false;
            defer if (!decision_transferred) decision.deinit(call_ctx.allocator);

            switch (decision.action) {
                .allow => {},
                .deny => {
                    traceDeniedWebSearch(.{}, call, decision.denial_reason orelse .policy_denied);
                    return .{ .failure = try deniedToolResultBody(call_ctx.allocator, input.tool.name, decision) };
                },
                .ask => {
                    traceDeniedWebSearch(.{}, call, .permission_required);
                    return .{ .failure = try tool_result_errors.toolPermissionDeniedJson(call_ctx.allocator, input.tool.name, .permission_required) };
                },
            }

            const captured_command = input.tool.executor_kind == .run_command or
                if (input.tool.captured_command_fn) |classify|
                    classify(input.value)
                else
                    false;
            if (captured_command) {
                const authority = switch (try commandAuthority(call_ctx, call, input.tool.name, decision)) {
                    .authority => |value| value,
                    .failure => |body| return .{ .failure = body },
                };
                call_ctx.execution_authority = switch (authority) {
                    .run_command => |command_authority| .{ .run_command = command_authority },
                    else => {
                        return .{ .failure = try call_ctx.allocator.dupe(u8, "captured command permission returned invalid execution authority") };
                    },
                };
            } else {
                if (decision.execution_authority != null) {
                    return .{ .failure = try call_ctx.allocator.dupe(u8, "non-command permission returned command execution authority") };
                }
                call_ctx.execution_authority = .ordinary;
            }

            if (core_permissions.isFilesystemMutationTool(input.tool.name)) {
                call_ctx.decision_target_path = decision_path;
                var execution_decision = permission_gate.decideOrdinary(input.tool, input.value, call_ctx);
                call_ctx.decision_target_path = null;
                defer execution_decision.deinit(call_ctx.allocator);
                switch (execution_decision.action) {
                    .allow => {},
                    .deny => {
                        return .{ .failure = try deniedToolResultBody(call_ctx.allocator, input.tool.name, execution_decision) };
                    },
                    .ask => {
                        return .{ .failure = try tool_result_errors.toolPermissionDeniedJson(call_ctx.allocator, input.tool.name, .permission_required) };
                    },
                }
            }

            const admitted = AdmissionResult{ .admitted = .{
                .tool = input.tool,
                .input = input.value,
                .context = call_ctx,
                .permission_decision = decision,
            } };
            input_transferred = true;
            decision_transferred = true;
            return admitted;
        },
    }
}

pub const DispatchResult = struct {
    model_content_kind: ModelContentKind = .ordinary,
    status: Status,
    body: []u8,
    images: []core_types.ToolImage = &.{},
    status_detail: ?[]u8 = null,
    inner_usage: ?core_types.ToolUsage = null,
    web_search_completion: ?core_types.WebSearchCompletion = null,
    web_fetch_completion: ?core_types.WebFetchCompletion = null,
    tool_result_memory: ?core_types.ToolResultMemory = null,
    command_result_json: ?[]const u8 = null,

    pub const Status = enum {
        success,
        failure,
    };

    pub fn deinit(self: DispatchResult, alloc: Allocator) void {
        alloc.free(self.body);
        core_types.freeToolImages(alloc, self.images);
        if (self.status_detail) |detail| alloc.free(detail);
        if (self.command_result_json) |json| alloc.free(@constCast(json));
        if (self.tool_result_memory) |memory| {
            if (memory.command_output_replay) |replay| switch (replay) {
                .available => |descriptor| alloc.free(@constCast(descriptor.handle)),
                .unavailable => {},
            };
        }
    }
};

pub const AuthorizedDispatchResult = struct {
    status: DispatchResult.Status,
    body: []u8,
    images: []core_types.ToolImage = &.{},

    pub fn deinit(self: AuthorizedDispatchResult, alloc: Allocator) void {
        alloc.free(self.body);
        core_types.freeToolImages(alloc, self.images);
    }
};

const CommandAuthority = union(enum) {
    authority: command_admission.ToolExecutionAuthority,
    failure: []u8,
};

fn commandAuthority(
    call_ctx: DispatchContext,
    call: message.ToolCall,
    tool_name: []const u8,
    decision: permission_gate.Decision,
) !CommandAuthority {
    if (decision.execution_authority) |authority| return .{ .authority = authority };
    const source = call_ctx.command_outcome orelse return .{
        .failure = try call_ctx.allocator.dupe(u8, "captured command permission allowed without execution authority"),
    };
    const outcome = source.outcome(source.context, call_ctx.allocator, call, call_ctx.permission_mode) catch |err| return .{
        .failure = try call_ctx.allocator.print("captured command permission failed: {s}", .{@errorName(err)}),
    };
    if (outcome.tool_failure) |text| return .{ .failure = try call_ctx.allocator.dupe(u8, text) };
    if (outcome.decision.isDenied()) {
        const reason: core_types.ToolPermissionDenialReason = if (outcome.decision == .permission_required) .permission_required else .policy_denied;
        return .{ .failure = try tool_result_errors.toolPermissionDeniedJson(call_ctx.allocator, tool_name, reason) };
    }
    const authority = outcome.execution_authority orelse return .{
        .failure = try call_ctx.allocator.dupe(u8, "captured command permission returned no execution authority"),
    };
    return .{ .authority = authority };
}

pub fn dispatchToolCall(ctx: DispatchContext, registry: Registry, call: message.ToolCall) DispatchError!DispatchResult {
    var captured_usage: ?core_types.ToolUsage = null;
    var captured_web_search_completion: ?core_types.WebSearchCompletion = null;
    var captured_web_fetch_completion: ?core_types.WebFetchCompletion = null;
    var captured_tool_result_memory: ?core_types.ToolResultMemory = null;
    var captured_model_content_kind: ModelContentKind = .ordinary;
    var captured_command_result_json: ?[]const u8 = null;
    var call_ctx = ctx;
    if (call_ctx.inner_usage_sink == null) call_ctx.inner_usage_sink = &captured_usage;
    if (call_ctx.web_search_completion_sink == null) call_ctx.web_search_completion_sink = &captured_web_search_completion;
    if (call_ctx.web_fetch_completion_sink == null) call_ctx.web_fetch_completion_sink = &captured_web_fetch_completion;
    if (call_ctx.tool_result_memory_sink == null) call_ctx.tool_result_memory_sink = &captured_tool_result_memory;
    if (call_ctx.model_content_kind_sink == null) call_ctx.model_content_kind_sink = &captured_model_content_kind;
    call_ctx.model_content_kind_sink.?.* = .ordinary;
    if (call_ctx.command_result_json_sink == null) call_ctx.command_result_json_sink = &captured_command_result_json;

    const admission = try admitToolCall(call_ctx, registry, call);
    switch (admission) {
        .not_registered => return failure(try call_ctx.allocator.print("unknown tool: {s}", .{call.name})),
        .failure => |reason| return failure(reason),
        .admitted => |admitted| {
            defer admitted.deinit();

            const result = try admitted.tool.call(admitted.context, admitted.input);
            const inner_usage = if (admitted.context.inner_usage_sink) |slot| slot.* else captured_usage;
            const web_search_completion = if (admitted.context.web_search_completion_sink) |slot| slot.* else captured_web_search_completion;
            const web_fetch_completion = if (admitted.context.web_fetch_completion_sink) |slot| slot.* else captured_web_fetch_completion;
            const tool_result_memory = if (admitted.context.tool_result_memory_sink) |slot| slot.* else captured_tool_result_memory;
            const command_result_json = if (admitted.context.command_result_json_sink) |slot| slot.* else captured_command_result_json;
            const output = result.intoAuthorized();
            return .{
                .status = output.status,
                .model_content_kind = if (output.status == .success)
                    if (admitted.context.model_content_kind_sink) |kind| kind.* else .ordinary
                else
                    .ordinary,
                .body = output.body,
                .images = output.images,
                .inner_usage = inner_usage,
                .web_search_completion = web_search_completion,
                .web_fetch_completion = web_fetch_completion,
                .tool_result_memory = tool_result_memory,
                .command_result_json = command_result_json,
            };
        },
    }
}

pub fn dispatchAuthorizedToolCall(
    ctx: DispatchContext,
    registry: Registry,
    call: message.ToolCall,
) DispatchError!AuthorizedDispatchResult {
    if (ctx.execution_authority == null) {
        return .{ .status = .failure, .body = try ctx.allocator.dupe(u8, unauthorized_execution_body) };
    }
    const validated = try decodeAndValidateRegisteredToolCall(ctx, registry, call);
    switch (validated) {
        .not_registered => return .{ .status = .failure, .body = try ctx.allocator.print("unknown tool: {s}", .{call.name}) },
        .failure => |reason| return .{ .status = .failure, .body = reason },
        .input => |input| {
            defer input.value.deinit(ctx.allocator);

            if (try writeRootRefusal(ctx, input.tool.executor_kind, call)) |body| {
                return .{ .status = .failure, .body = body };
            }
            const result = try input.tool.call(ctx, input.value);
            reportTurnStop(ctx, input.tool.executor_kind, input.value);
            if (input.tool.cancel_if_requested_after_call and
                ctx.cancel_flag != null and
                ctx.cancel_flag.?.load(.seq_cst))
            {
                result.deinit(ctx.allocator);
                return error.Cancelled;
            }
            return result.intoAuthorized();
        },
    }
}

const unauthorized_execution_body = "Tool call has no permission grant; it was not executed.";

pub fn writeRootRefusal(ctx: DispatchContext, kind: ExecutorKind, call: message.ToolCall) DispatchError!?[]u8 {
    const root = ctx.write_root orelse return null;
    switch (kind) {
        .write_file, .edit_file => return writePathRefusal(ctx, root, call),
        .terminal => {
            if (!std.mem.eql(u8, call.name, bash_tool_name)) return null;
            return bashGuardRefusal(ctx, root, call);
        },
        else => return null,
    }
}

const bash_tool_name = "Bash";

fn writePathRefusal(ctx: DispatchContext, root: []const u8, call: message.ToolCall) DispatchError!?[]u8 {
    var parsed = std.json.parseFromSlice(std.json.Value, ctx.allocator, call.arguments_json, .{}) catch return null;
    defer parsed.deinit();
    const fields = switch (parsed.value) {
        .object => |map| map,
        else => return null,
    };
    const file_path = switch (fields.get("file_path") orelse return null) {
        .string => |text| text,
        else => return null,
    };
    var arena = std.heap.ArenaAllocator.init(ctx.allocator);
    defer arena.deinit();
    const target = if (std.Io.Dir.path.isAbsolute(file_path) or std.mem.startsWith(u8, file_path, "~"))
        file_path
    else
        try std.Io.Dir.path.join(arena.allocator(), &.{ root, file_path });
    _ = workspace_access.AccessScope.primaryOnly(root).resolvePath(arena.allocator(), target, .create) catch return try ctx.allocator.print(
        "tower workers may only write inside their own worktree ({s}) — denied: {s}. Out-of-scope changes are not yours to make: file them with TowerFinding or ask the tower via TowerSend.",
        .{ root, file_path },
    );
    return null;
}

fn bashGuardRefusal(ctx: DispatchContext, root: []const u8, call: message.ToolCall) DispatchError!?[]u8 {
    const main = towerMainCheckout(root) orelse return null;
    var arena_state = std.heap.ArenaAllocator.init(ctx.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var parsed = std.json.parseFromSlice(std.json.Value, ctx.allocator, call.arguments_json, .{}) catch return null;
    defer parsed.deinit();
    const fields = switch (parsed.value) {
        .object => |map| map,
        else => return null,
    };
    const command = jsonString(fields, "command") orelse return null;
    if (!bash_guard.needsGuard(command)) return null;
    if (!towerWorkspaceOwned(arena, main)) return null;
    const cwd = try bashGuardCwd(arena, ctx, jsonString(fields, "cwd"));
    const reason = (try bash_guard.analyze(arena, .{
        .command = command,
        .cwd = cwd,
        .main_checkout = main,
        .home = io_mod.getenv("HOME") orelse "",
    })) orelse return null;
    return try ctx.allocator.dupe(u8, reason);
}

fn towerMainCheckout(root: []const u8) ?[]const u8 {
    const marker = "/" ++ tower_paths.worktrees_dir;
    const index = std.mem.lastIndexOf(u8, root, marker) orelse return null;
    return root[0..index];
}

fn towerWorkspaceOwned(arena: Allocator, main: []const u8) bool {
    var store: tower_store.Store = .{ .root = main };
    const state = store.load(arena) catch |err| return towerLoadFailsClosed(err, store.refusal);
    const session = state.sessionId orelse return false;
    return session.len > 0;
}

fn towerLoadFailsClosed(err: anyerror, refusal: []const u8) bool {
    return switch (err) {
        error.TowerRefused => !std.mem.eql(u8, refusal, tower_store.not_initialized_message),
        else => true,
    };
}

fn bashGuardCwd(arena: Allocator, ctx: DispatchContext, requested: ?[]const u8) Allocator.Error![]const u8 {
    const primary = if (ctx.access_scope) |scope| scope.primary_directory else ctx.workspace_root;
    const value = requested orelse return primary;
    if (std.Io.Dir.path.isAbsolute(value)) return value;
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ primary, value });
}

fn jsonString(fields: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    return switch (fields.get(key) orelse return null) {
        .string => |text| text,
        else => null,
    };
}

test "a write root refuses a Bash command the tower guard vetoes in an owned workspace and admits the rest" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), ".tower/comms");
    try tmp.dir.writeFile(io_mod.getIo(), .{ .sub_path = ".tower/comms/state.json", .data = "{\"base\":\"main\",\"createdAt\":\"2026-01-01T00:00:00.000Z\",\"sessionId\":\"session-1\"}" });
    try tmp.dir.createDirPath(io_mod.getIo(), ".tower/worktrees/wt-1");
    const main = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(main);
    const worktree = try std.fmt.allocPrint(alloc, "{s}/.tower/worktrees/wt-1", .{main});
    defer alloc.free(worktree);
    const ctx = DispatchContext{ .allocator = alloc, .workspace_root = worktree, .write_root = worktree };
    const protocol = try std.fmt.allocPrint(alloc, "{{\"command\":\"rm -rf {s}/.tower/comms\"}}", .{main});
    defer alloc.free(protocol);
    const removal = message.ToolCall{ .id = "call-4", .name = "Bash", .arguments_json = protocol };
    const refused = (try writeRootRefusal(ctx, .terminal, removal)).?;
    defer alloc.free(refused);
    try std.testing.expect(std.mem.find(u8, refused, "tower protocol paths") != null);
    const inside = message.ToolCall{ .id = "call-5", .name = "Bash", .arguments_json = "{\"command\":\"rm -rf build\"}" };
    try std.testing.expect((try writeRootRefusal(ctx, .terminal, inside)) == null);
    const unowned = DispatchContext{ .allocator = alloc, .workspace_root = "/nowhere/.tower/worktrees/wt-1", .write_root = "/nowhere/.tower/worktrees/wt-1" };
    const unguarded = message.ToolCall{ .id = "call-6", .name = "Bash", .arguments_json = "{\"command\":\"rm -rf /nowhere/.tower/comms\"}" };
    try std.testing.expect((try writeRootRefusal(unowned, .terminal, unguarded)) == null);
}

test "tower guard treats an out-of-memory load as owned so the guard still runs" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), ".tower/comms");
    try tmp.dir.writeFile(io_mod.getIo(), .{ .sub_path = ".tower/comms/state.json", .data = "{\"sessionId\":\"session-1\"}" });
    const main = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(main);
    var failing = std.testing.FailingAllocator.init(alloc, .{ .fail_index = 0 });
    var arena_state = std.heap.ArenaAllocator.init(failing.allocator());
    defer arena_state.deinit();
    try std.testing.expect(towerWorkspaceOwned(arena_state.allocator(), main));
}

test "tower guard treats an unreadable state file as owned so the guard still runs" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), ".tower/comms/state.json");
    const main = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(main);
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    try std.testing.expect(towerWorkspaceOwned(arena_state.allocator(), main));
}

test "tower guard treats a corrupt state file as owned so the guard still runs" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), ".tower/comms");
    try tmp.dir.writeFile(io_mod.getIo(), .{ .sub_path = ".tower/comms/state.json", .data = "{not json" });
    const main = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(main);
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    try std.testing.expect(towerWorkspaceOwned(arena_state.allocator(), main));
}

test "tower guard treats a lost state file under an existing tower root as owned so the guard still runs" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), ".tower/worktrees/wt-1");
    const main = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(main);
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    try std.testing.expect(towerWorkspaceOwned(arena_state.allocator(), main));
}

test "tower guard leaves an uninitialized repository unowned" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const main = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(main);
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    try std.testing.expect(!towerWorkspaceOwned(arena_state.allocator(), main));
}

test "tower guard leaves a state file without a session unowned" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), ".tower/comms");
    try tmp.dir.writeFile(io_mod.getIo(), .{ .sub_path = ".tower/comms/state.json", .data = "{\"base\":\"main\",\"createdAt\":\"2026-01-01T00:00:00.000Z\"}" });
    const main = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(main);
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    try std.testing.expect(!towerWorkspaceOwned(arena_state.allocator(), main));
}

test "a write root refuses a Write or Edit whose path leaves the worktree and admits one inside it" {
    const alloc = std.testing.allocator;
    const ctx = DispatchContext{ .allocator = alloc, .write_root = "/repo/.tower/worktrees/wt-1" };
    const inside = message.ToolCall{ .id = "call-1", .name = "Write", .arguments_json = "{\"file_path\":\"/repo/.tower/worktrees/wt-1/src/a.zig\",\"content\":\"x\"}" };
    const relative = message.ToolCall{ .id = "call-2", .name = "Edit", .arguments_json = "{\"file_path\":\"src/b.zig\"}" };
    const outside = message.ToolCall{ .id = "call-3", .name = "Edit", .arguments_json = "{\"file_path\":\"/repo/src/a.zig\"}" };
    try std.testing.expect((try writeRootRefusal(ctx, .write_file, inside)) == null);
    try std.testing.expect((try writeRootRefusal(ctx, .edit_file, relative)) == null);
    const refused = (try writeRootRefusal(ctx, .edit_file, outside)).?;
    defer alloc.free(refused);
    try std.testing.expect(std.mem.find(u8, refused, "/repo/src/a.zig") != null);
    try std.testing.expect((try writeRootRefusal(ctx, .read_file, outside)) == null);
    try std.testing.expect((try writeRootRefusal(DispatchContext{ .allocator = alloc }, .edit_file, outside)) == null);
}

pub fn reportInnerUsage(ctx: DispatchContext, usage: core_types.ToolUsage) void {
    const sink = ctx.inner_usage_sink orelse return;
    sink.* = usage;
}

pub fn reportWebSearchCompletion(ctx: DispatchContext, completion: core_types.WebSearchCompletion) void {
    const sink = ctx.web_search_completion_sink orelse return;
    sink.* = completion;
}

pub fn reportWebFetchCompletion(ctx: DispatchContext, completion: core_types.WebFetchCompletion) void {
    const sink = ctx.web_fetch_completion_sink orelse return;
    sink.* = completion;
}

pub fn reportToolResultMemory(ctx: DispatchContext, memory: core_types.ToolResultMemory) void {
    const sink = ctx.tool_result_memory_sink orelse return;
    sink.* = memory;
}

pub fn reportCommandResultJson(ctx: DispatchContext, json: []const u8) void {
    const sink = ctx.command_result_json_sink orelse return;
    sink.* = json;
}

pub fn reportCommittedFileHandoff(ctx: DispatchContext, handoff: file_mutation.CommittedFileHandoff) void {
    const sink = ctx.committed_file_handoff_sink orelse return handoff.deinit(ctx.allocator);
    sink.* = handoff;
}

pub fn reportPermissionDenied(ctx: DispatchContext) void {
    const sink = ctx.permission_denied_sink orelse return;
    sink.* = true;
}

pub fn reportResultCommit(ctx: DispatchContext, token: result_commit.Token) void {
    const sink = ctx.result_commit_sink orelse return;
    sink.* = token;
}

pub fn reportTurnStop(ctx: DispatchContext, kind: ExecutorKind, input: ToolInput) void {
    const sink = ctx.turn_stop_sink orelse return;
    sink.* = .{
        .batch = goal_tools.stopsBatch(kind, input),
        .turn = goal_tools.stopsTurn(kind, input),
    };
}

pub fn reportSelectedDynamicTool(
    ctx: DispatchContext,
    name: []const u8,
    schema_json: []const u8,
    binding: ?tool_mcp_runtime.Binding,
) error{OutOfMemory}!void {
    const sink = ctx.on_selected_dynamic_tool orelse return;
    try sink(ctx.selected_dynamic_tool_ctx, name, schema_json, binding);
}

pub fn reportContextNotice(ctx: DispatchContext, notice: []const u8) error{OutOfMemory}!void {
    const sink = ctx.on_context_notice orelse return;
    try sink(ctx.context_notice_ctx, notice);
}

pub fn localToolAvailabilityFailure(
    ctx: DispatchContext,
    tool: *const Tool,
    input: ToolInput,
) DispatchError!?[]u8 {
    return switch (tool.executor_kind) {
        .web_search => if (ctx.tool_capabilities.web_search_runtime_ready)
            null
        else
            try ctx.allocator.dupe(u8, web_search_unavailable_message),
        .terminal => if (tool.captured_command_fn != null and tool.captured_command_fn.?(input))
            null
        else if (tool.process_local_fn != null and
            tool.process_local_fn.?(input) and
            ctx.managed_executions != null)
            null
        else if (!ctx.tool_capabilities.terminalAvailable())
            try ctx.allocator.dupe(u8, terminal_unavailable_message)
        else if (ctx.session_child_capability != null)
            null
        else
            try tool_result_errors.toolExecutionFailureJson(ctx.allocator, .{
                .tool_name = tool.name,
                .message = terminal_saved_session_required_message,
                .suggestion = terminal_saved_session_required_suggestion,
            }),
        else => null,
    };
}

pub fn localToolAvailabilityFailureForCall(
    ctx: DispatchContext,
    registry: Registry,
    call: message.ToolCall,
) DispatchError!?[]u8 {
    const validated = try decodeAndValidateRegisteredToolCall(ctx, registry, call);
    return switch (validated) {
        .not_registered, .failure => null,
        .input => |input| blk: {
            defer input.value.deinit(ctx.allocator);
            break :blk try localToolAvailabilityFailure(ctx, input.tool, input.value);
        },
    };
}

fn failure(body: []u8) DispatchResult {
    return .{ .status = .failure, .body = body };
}

fn deniedToolResultBody(alloc: Allocator, tool_name: []const u8, decision: permission_gate.Decision) ![]u8 {
    if (decision.structured_model_output) return alloc.dupe(u8, decision.reason);
    return tool_result_errors.toolPermissionDeniedJson(alloc, tool_name, decision.denial_reason orelse .policy_denied);
}

pub fn traceDeniedWebSearch(ctx: debug_trace.TraceContext, call: message.ToolCall, reason: core_types.ToolPermissionDenialReason) void {
    if (!core_permissions.isWebSearchToolName(call.name)) return;

    var arena_state = std.heap.ArenaAllocator.init(std.heap.c_allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var parsed = std.json.parseFromSlice(std.json.Value, arena, call.arguments_json, .{}) catch {
        debug_trace.eventf("permission", "web_search_denied", ctx, "call_id={s} tool_name={s} query=<invalid-json> reason={s}", .{ call.id, call.name, @tagName(reason) });
        return;
    };
    defer parsed.deinit();
    if (parsed.value != .object) return;
    const query_value = parsed.value.object.get("query") orelse return;
    if (query_value != .string) return;

    const masked = text_utils.maskSecrets(arena, query_value.string) catch "<redaction-error>";
    var preview_buf: [160]u8 = undefined;
    const query_preview = debug_trace.terminalPreview(&preview_buf, masked);
    debug_trace.eventf("permission", "web_search_denied", ctx, "call_id={s} tool_name={s} query={s} query_bytes={d} reason={s}", .{ call.id, call.name, query_preview, query_value.string.len, @tagName(reason) });
}

const MockInput = struct {
    read_only: bool = true,
    irreversible: bool = false,
};

fn mockInputDeinit(ptr: *anyopaque, alloc: Allocator) void {
    const input: *MockInput = @ptrCast(@alignCast(ptr));
    alloc.destroy(input);
}

fn decodeMock(ctx: DispatchContext, args_json: []const u8) DispatchError!DecodeResult {
    if (std.mem.eql(u8, args_json, "invalid_args_error")) {
        return error.InvalidToolArguments;
    }

    if (std.mem.eql(u8, args_json, "decode_error")) {
        return .{ .failure = try ctx.allocator.dupe(u8, "invalid mock arguments") };
    }

    const input = try ctx.allocator.create(MockInput);
    input.* = .{
        .read_only = !std.mem.eql(u8, args_json, "deny"),
        .irreversible = std.mem.eql(u8, args_json, "irreversible"),
    };
    return .{ .input = .{ .ptr = input, .deinit_fn = mockInputDeinit } };
}

fn validateMock(ctx: DispatchContext, input: ToolInput) DispatchError!?[]u8 {
    _ = input;
    _ = ctx;
    return null;
}

fn rejectMock(ctx: DispatchContext, input: ToolInput) DispatchError!?[]u8 {
    _ = input;
    return try ctx.allocator.dupe(u8, "validation rejected input");
}

fn callMock(ctx: DispatchContext, input: ToolInput) DispatchError!ToolResult {
    _ = input;
    return .{ .success = try ctx.allocator.dupe(u8, "mock ok") };
}

fn mockReadsOnly(input: ToolInput) bool {
    return input.as(MockInput).read_only;
}

fn mockIrreversible(input: ToolInput) bool {
    return input.as(MockInput).irreversible;
}

fn askDecision(_: *const Tool, _: ToolInput, _: DispatchContext) permission_gate.Decision {
    return .{ .action = .ask, .reason = "side effect requires confirmation" };
}

var unavailable_web_search_permission_count: usize = 0;
var unavailable_web_search_execution_count: usize = 0;

fn countWebSearchPermission(_: *const Tool, _: ToolInput, _: DispatchContext) permission_gate.Decision {
    unavailable_web_search_permission_count += 1;
    return .{ .action = .allow, .reason = "test allow" };
}

fn denyWebSearchPermission(_: *const Tool, _: ToolInput, _: DispatchContext) permission_gate.Decision {
    unavailable_web_search_permission_count += 1;
    return .{ .action = .deny, .reason = "test deny", .denial_reason = .user_denied };
}

fn countWebSearchExecution(ctx: DispatchContext, _: ToolInput) DispatchError!ToolResult {
    unavailable_web_search_execution_count += 1;
    return .{ .success = try ctx.allocator.dupe(u8, "unexpected execution") };
}

const mock_tool = Tool{
    .name = "mock_tool",
    .description = "Mock tool used by dispatch tests.",
    .model_schema = .{
        .name = "mock_tool",
        .description = "Mock tool used by dispatch tests.",
    },
    .decode = decodeMock,
    .validate = validateMock,
    .call = callMock,
    .reads_only_fn = mockReadsOnly,
    .irreversible_fn = mockIrreversible,
};

fn matchesCompatibilityFixture(_: []const u8) bool {
    return true;
}

fn executeCompatibilityFixture(ctx: DispatchContext, _: []const u8) DispatchError!ToolResult {
    return .{ .success = try ctx.allocator.dupe(u8, "compatibility fixture") };
}

const first_compatibility_tool = blk: {
    var tool = mock_tool;
    tool.name = "first_compatibility";
    tool.run_command_compatibility = .{
        .matches = matchesCompatibilityFixture,
        .execute = executeCompatibilityFixture,
    };
    break :blk tool;
};

const second_compatibility_tool = blk: {
    var tool = mock_tool;
    tool.name = "second_compatibility";
    tool.run_command_compatibility = .{
        .matches = matchesCompatibilityFixture,
        .execute = executeCompatibilityFixture,
    };
    break :blk tool;
};

test "run command compatibility rejects overlapping matches" {
    const registry = Registry{ .tools = &.{ first_compatibility_tool, second_compatibility_tool } };

    try std.testing.expectError(
        error.AmbiguousRunCommandCompatibility,
        matchRunCommandCompatibility(registry, "matching command"),
    );
}

test "Registry.lookup returns hit and miss" {
    const registry = Registry{ .tools = &.{mock_tool} };

    try std.testing.expect(registry.lookup("mock_tool") != null);
    try std.testing.expect(registry.lookup("missing") == null);
}

test "classifyProgressLabel preserves registered order and label boundaries" {
    const first_tool = blk: {
        var tool = mock_tool;
        tool.action_label = "Running mock";
        tool.completed_action_label = "Shared label";
        break :blk tool;
    };
    const second_tool = blk: {
        var tool = mock_tool;
        tool.name = "second_mock_tool";
        tool.action_label = "Shared label";
        tool.completed_action_label = "Ran mock";
        break :blk tool;
    };
    const registry = Registry{ .tools = &.{ first_tool, second_tool } };

    try std.testing.expectEqual(ProgressLabelKind.started, classifyProgressLabel(registry, "Running mock"));
    try std.testing.expectEqual(ProgressLabelKind.started, classifyProgressLabel(registry, "Running mock value"));
    try std.testing.expectEqual(ProgressLabelKind.completed, classifyProgressLabel(registry, "Shared label value"));
    try std.testing.expectEqual(ProgressLabelKind.completed, classifyProgressLabel(registry, "Ran mock value"));
    try std.testing.expectEqual(ProgressLabelKind.none, classifyProgressLabel(registry, "Running mockery"));
    try std.testing.expectEqual(ProgressLabelKind.none, classifyProgressLabel(registry, "Unknown tool"));
}

test "toolLabelValue reads the label field named by registered metadata" {
    const labeled_tool = Tool{
        .name = "labeled_tool",
        .description = "Labeled mock tool.",
        .model_schema = .{
            .name = "labeled_tool",
            .description = "Labeled mock tool.",
        },
        .label_arg_kind = .command,
        .decode = decodeMock,
        .call = callMock,
        .reads_only_fn = mockReadsOnly,
        .irreversible_fn = mockIrreversible,
    };

    var parsed = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, "{\"command\":\"zig build\",\"name\":\"ignored\"}", .{});
    defer parsed.deinit();
    try std.testing.expectEqualStrings("zig build", toolLabelValue(labeled_tool, parsed.value.object).?);
    try std.testing.expect(toolLabelValue(mock_tool, parsed.value.object) == null);
}

test "validateRegisteredToolCall distinguishes unregistered valid and rejected calls without execution" {
    const rejecting_tool = Tool{
        .name = "rejecting_tool",
        .description = "Rejecting mock tool.",
        .model_schema = .{
            .name = "rejecting_tool",
            .description = "Rejecting mock tool.",
        },
        .decode = decodeMock,
        .validate = rejectMock,
        .call = callMock,
        .reads_only_fn = mockReadsOnly,
        .irreversible_fn = mockIrreversible,
    };
    const registry = Registry{ .tools = &.{ mock_tool, rejecting_tool } };

    try std.testing.expectEqual(.not_registered, try validateRegisteredToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "c1",
        .name = "missing",
        .arguments_json = "{}",
    }));
    try std.testing.expectEqual(.valid, try validateRegisteredToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "c2",
        .name = "mock_tool",
        .arguments_json = "{}",
    }));

    const rejected = try validateRegisteredToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "c3",
        .name = "rejecting_tool",
        .arguments_json = "{}",
    });
    defer switch (rejected) {
        .failure => |reason| std.testing.allocator.free(reason),
        else => {},
    };
    try std.testing.expectEqualStrings("validation rejected input", rejected.failure);
}

test "dispatchToolCall materializes unknown tool failure" {
    const result = try dispatchToolCall(.{ .allocator = std.testing.allocator }, .{}, .{
        .id = "c1",
        .name = "missing",
        .arguments_json = "{}",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.failure, result.status);
    try std.testing.expectEqualStrings("unknown tool: missing", result.body);
}

test "dispatchToolCall materializes decode failure" {
    const registry = Registry{ .tools = &.{mock_tool} };
    const result = try dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "c1",
        .name = "mock_tool",
        .arguments_json = "decode_error",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.failure, result.status);
    try std.testing.expectEqualStrings("invalid mock arguments", result.body);
}

test "dispatchToolCall propagates decode errors" {
    const registry = Registry{ .tools = &.{mock_tool} };
    try std.testing.expectError(error.InvalidToolArguments, dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "c1",
        .name = "mock_tool",
        .arguments_json = "invalid_args_error",
    }));
}

test "dispatchToolCall materializes validate failure" {
    const rejecting_tool = Tool{
        .name = "rejecting_tool",
        .description = "Rejecting mock tool.",
        .model_schema = .{
            .name = "rejecting_tool",
            .description = "Rejecting mock tool.",
        },
        .decode = decodeMock,
        .validate = rejectMock,
        .call = callMock,
        .reads_only_fn = mockReadsOnly,
        .irreversible_fn = mockIrreversible,
    };
    const registry = Registry{ .tools = &.{rejecting_tool} };
    const result = try dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "c1",
        .name = "rejecting_tool",
        .arguments_json = "{}",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.failure, result.status);
    try std.testing.expectEqualStrings("validation rejected input", result.body);
}

test "dispatchToolCall allows and calls read-only tool" {
    const registry = Registry{ .tools = &.{mock_tool} };
    const result = try dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "c1",
        .name = "mock_tool",
        .arguments_json = "{}",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.success, result.status);
    try std.testing.expectEqualStrings("mock ok", result.body);
}

test "plan mode refuses a mutating call at admission and still runs a read-only one" {
    const registry = Registry{ .tools = &.{mock_tool} };
    var state: plan_mode.State = .{};
    state.set(true);

    const refused = try dispatchToolCall(.{ .allocator = std.testing.allocator, .plan_mode = &state }, registry, .{
        .id = "c1",
        .name = "mock_tool",
        .arguments_json = "deny",
    });
    defer refused.deinit(std.testing.allocator);
    try std.testing.expectEqual(.failure, refused.status);
    try std.testing.expect(std.mem.startsWith(u8, refused.body, "Plan mode is on, so mock_tool is refused."));

    const allowed = try dispatchToolCall(.{ .allocator = std.testing.allocator, .plan_mode = &state }, registry, .{
        .id = "c2",
        .name = "mock_tool",
        .arguments_json = "{}",
    });
    defer allowed.deinit(std.testing.allocator);
    try std.testing.expectEqual(.success, allowed.status);
    try std.testing.expectEqualStrings("mock ok", allowed.body);
}

fn allowPlanReadOnlyMock(_: DispatchContext, _: ToolInput) bool {
    return true;
}

const plan_read_only_mock = blk: {
    var tool = mock_tool;
    tool.name = "plan_read_only_mock";
    tool.plan_read_only_fn = allowPlanReadOnlyMock;
    break :blk tool;
};

test "plan mode admits a call that the tool's plan read-only check allows" {
    const registry = Registry{ .tools = &.{plan_read_only_mock} };
    var state: plan_mode.State = .{};
    state.set(true);
    const result = try dispatchToolCall(.{ .allocator = std.testing.allocator, .plan_mode = &state, .permission_mode = .yolo }, registry, .{
        .id = "c3",
        .name = "plan_read_only_mock",
        .arguments_json = "deny",
    });
    defer result.deinit(std.testing.allocator);
    try std.testing.expect(!std.mem.startsWith(u8, result.body, "Plan mode is on"));
}

fn mutatesEveryCall(_: ToolInput) bool {
    return false;
}

const plan_file_writer_mock = blk: {
    var tool = mock_tool;
    tool.name = "write_file";
    tool.reads_only_fn = mutatesEveryCall;
    break :blk tool;
};

test "plan mode admits a write to the plan file and names the plan file when it refuses another write" {
    const registry = Registry{ .tools = &.{plan_file_writer_mock} };
    var state: plan_mode.State = .{};
    state.set(true);
    const ctx: DispatchContext = .{
        .allocator = std.testing.allocator,
        .plan_mode = &state,
        .permission_mode = .yolo,
        .workspace_root = "/work/repo",
    };

    const refused = try dispatchToolCall(ctx, registry, .{
        .id = "c4",
        .name = "write_file",
        .arguments_json = "{\"path\":\"src/main.zig\"}",
    });
    defer refused.deinit(std.testing.allocator);
    try std.testing.expectEqual(.failure, refused.status);
    try std.testing.expectEqualStrings(
        "Plan mode is active. You may only write to the current plan file: /work/repo/.fx/plans/plan.md. Call ExitPlanMode to exit plan mode before editing other files.",
        refused.body,
    );

    const admitted = try admitToolCall(ctx, registry, .{
        .id = "c5",
        .name = "write_file",
        .arguments_json = "{\"path\":\"./.fx/plans/plan.md\"}",
    });
    switch (admitted) {
        .failure => |reason| {
            defer std.testing.allocator.free(reason);
            try std.testing.expect(!std.mem.startsWith(u8, reason, "Plan mode is"));
        },
        .admitted => |call| call.deinit(),
        .not_registered => return error.TestExpectedEqual,
    }
}

test "callIsPlanReadOnly honours the tool's plan read-only check and still refuses writes" {
    try std.testing.expect(callIsPlanReadOnly(std.testing.allocator, &plan_read_only_mock, "deny", ""));
    try std.testing.expect(!callIsPlanReadOnly(std.testing.allocator, &mock_tool, "deny", ""));
    try std.testing.expect(callIsPlanReadOnly(std.testing.allocator, &mock_tool, "{}", ""));
    try std.testing.expect(!callIsPlanReadOnly(std.testing.allocator, &plan_read_only_mock, "decode_error", ""));
}

test "callIsReadOnly reads the decoded input and treats undecodable calls as mutating" {
    try std.testing.expect(callIsReadOnly(std.testing.allocator, &mock_tool, "{}"));
    try std.testing.expect(!callIsReadOnly(std.testing.allocator, &mock_tool, "deny"));
    try std.testing.expect(!callIsReadOnly(std.testing.allocator, &mock_tool, "decode_error"));
    try std.testing.expect(!callIsReadOnly(std.testing.allocator, &mock_tool, "invalid_args_error"));
}

var run_code_route_calls: usize = 0;

fn countRunCodeRouteCall(ctx: DispatchContext, _: ToolInput) DispatchError!ToolResult {
    run_code_route_calls += 1;
    return .{ .success = try ctx.allocator.dupe(u8, "executed") };
}

const run_code_route_tool = blk: {
    var tool = mock_tool;
    tool.name = "run_code";
    tool.call = countRunCodeRouteCall;
    break :blk tool;
};

const playwriter_route_tool = blk: {
    var tool = run_code_route_tool;
    tool.name = "playwriter_execute";
    break :blk tool;
};

const fx_route_tool = blk: {
    var tool = run_code_route_tool;
    tool.name = "fx_run_code";
    break :blk tool;
};

test "run_code_route runs a permitted call through the dispatch route" {
    run_code_route_calls = 0;
    const registry = Registry{ .tools = &.{run_code_route_tool} };
    const result = try dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "route-permitted",
        .name = "run_code",
        .arguments_json = "{}",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.success, result.status);
    try std.testing.expectEqual(@as(usize, 1), run_code_route_calls);
}

test "run_code_route refuses a denied call and never executes it" {
    run_code_route_calls = 0;
    const registry = Registry{ .tools = &.{run_code_route_tool} };
    const result = try dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "route-denied",
        .name = "run_code",
        .arguments_json = "deny",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.failure, result.status);
    try expectPermissionDeniedBody(result.body, "run_code", .permission_required);
    try std.testing.expectEqual(@as(usize, 0), run_code_route_calls);
}

test "run_code_route sends gm and playwriter named calls through the same gate" {
    run_code_route_calls = 0;
    const registry = Registry{ .tools = &.{ playwriter_route_tool, fx_route_tool } };

    const denied_playwriter = try dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "route-playwriter-denied",
        .name = "playwriter_execute",
        .arguments_json = "deny",
    });
    defer denied_playwriter.deinit(std.testing.allocator);
    try std.testing.expectEqual(.failure, denied_playwriter.status);
    try expectPermissionDeniedBody(denied_playwriter.body, "playwriter_execute", .permission_required);

    const denied_fx = try dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "route-fx-denied",
        .name = "fx_run_code",
        .arguments_json = "deny",
    });
    defer denied_fx.deinit(std.testing.allocator);
    try expectPermissionDeniedBody(denied_fx.body, "fx_run_code", .permission_required);
    try std.testing.expectEqual(@as(usize, 0), run_code_route_calls);

    const allowed_fx = try dispatchToolCall(.{ .allocator = std.testing.allocator, .permission_mode = .yolo }, registry, .{
        .id = "route-fx-allowed",
        .name = "fx_run_code",
        .arguments_json = "deny",
    });
    defer allowed_fx.deinit(std.testing.allocator);
    try std.testing.expectEqual(.success, allowed_fx.status);
    try std.testing.expectEqual(@as(usize, 1), run_code_route_calls);
}

test "run_code_route refuses an authorized dispatch that carries no permission grant" {
    run_code_route_calls = 0;
    const registry = Registry{ .tools = &.{run_code_route_tool} };
    const refused = try dispatchAuthorizedToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "route-ungranted",
        .name = "run_code",
        .arguments_json = "{}",
    });
    defer refused.deinit(std.testing.allocator);

    try std.testing.expectEqual(.failure, refused.status);
    try std.testing.expectEqual(@as(usize, 0), run_code_route_calls);

    const granted = try dispatchAuthorizedToolCall(.{ .allocator = std.testing.allocator, .execution_authority = .ordinary }, registry, .{
        .id = "route-granted",
        .name = "run_code",
        .arguments_json = "{}",
    });
    defer granted.deinit(std.testing.allocator);

    try std.testing.expectEqual(.success, granted.status);
    try std.testing.expectEqual(@as(usize, 1), run_code_route_calls);
}

test "dispatchToolCall denies non-read-only tool through gate" {
    const registry = Registry{ .tools = &.{mock_tool} };
    const result = try dispatchToolCall(.{ .allocator = std.testing.allocator }, registry, .{
        .id = "c1",
        .name = "mock_tool",
        .arguments_json = "deny",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.failure, result.status);
    try expectPermissionDeniedBody(result.body, "mock_tool", .permission_required);
}

test "dispatchToolCall downgrades ask decision to deny result" {
    const registry = Registry{ .tools = &.{mock_tool} };
    const result = try dispatchToolCall(.{
        .allocator = std.testing.allocator,
        .permission_decider = askDecision,
    }, registry, .{
        .id = "c1",
        .name = "mock_tool",
        .arguments_json = "{}",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.failure, result.status);
    try expectPermissionDeniedBody(result.body, "mock_tool", .permission_required);
}

fn checkAdmitToolCallAskFailureAllocationFailures(alloc: Allocator) !void {
    const registry = Registry{ .tools = &.{mock_tool} };
    const admission = try admitToolCall(.{
        .allocator = alloc,
        .permission_decider = askDecision,
    }, registry, .{
        .id = "c1",
        .name = "mock_tool",
        .arguments_json = "{}",
    });

    switch (admission) {
        .failure => |body| {
            defer alloc.free(body);
            try expectPermissionDeniedBody(body, "mock_tool", .permission_required);
        },
        else => return error.TestUnexpectedResult,
    }
}

test "admitToolCall cleans decoded input across ask failure-body allocation failures" {
    try std.testing.checkAllAllocationFailures(
        testing_allocator.no_resize,
        checkAdmitToolCallAskFailureAllocationFailures,
        .{},
    );
}

test "dispatchToolCall rejects unavailable WebSearch before permission or execution" {
    unavailable_web_search_permission_count = 0;
    unavailable_web_search_execution_count = 0;
    const web_search = Tool{
        .name = "WebSearch",
        .description = "Web search dispatch fixture.",
        .model_schema = .{
            .name = "WebSearch",
            .description = "Web search dispatch fixture.",
        },
        .executor_kind = .web_search,
        .decode = decodeMock,
        .call = countWebSearchExecution,
        .reads_only_fn = mockReadsOnly,
        .irreversible_fn = mockIrreversible,
    };
    const registry = Registry{ .tools = &.{web_search} };

    const result = try dispatchToolCall(.{
        .allocator = std.testing.allocator,
        .permission_decider = countWebSearchPermission,
    }, registry, .{
        .id = "c1",
        .name = "WebSearch",
        .arguments_json = "{}",
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(.failure, result.status);
    try std.testing.expectEqualStrings(web_search_unavailable_message, result.body);
    try std.testing.expectEqual(@as(usize, 0), unavailable_web_search_permission_count);
    try std.testing.expectEqual(@as(usize, 0), unavailable_web_search_execution_count);
}

test "dispatchToolCall traces denied WebSearch query without secrets or execution" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(root);
    const trace_path = try std.Io.Dir.path.join(alloc, &.{ root, "web-search-denied-trace.log" });
    defer alloc.free(trace_path);

    debug_trace.resetForTest();
    defer debug_trace.resetForTest();
    try debug_trace.configureForTestWithScopes(alloc, trace_path, "permission");

    unavailable_web_search_permission_count = 0;
    unavailable_web_search_execution_count = 0;
    const web_search = Tool{
        .name = "WebSearch",
        .description = "Web search dispatch fixture.",
        .model_schema = .{
            .name = "WebSearch",
            .description = "Web search dispatch fixture.",
        },
        .executor_kind = .web_search,
        .decode = decodeMock,
        .call = countWebSearchExecution,
        .reads_only_fn = mockReadsOnly,
        .irreversible_fn = mockIrreversible,
    };
    const registry = Registry{ .tools = &.{web_search} };

    const result = try dispatchToolCall(.{
        .allocator = alloc,
        .permission_decider = denyWebSearchPermission,
        .tool_capabilities = .{ .web_search_runtime_ready = true },
    }, registry, .{
        .id = "c1",
        .name = "WebSearch",
        .arguments_json = "{\"query\":\"latest AI_GATEWAY_API_KEY=secret-value news\"}",
    });
    defer result.deinit(alloc);
    debug_trace.shutdown();

    try expectPermissionDeniedBody(result.body, "WebSearch", .user_denied);
    try std.testing.expectEqual(@as(usize, 1), unavailable_web_search_permission_count);
    try std.testing.expectEqual(@as(usize, 0), unavailable_web_search_execution_count);

    var file = try std.Io.Dir.openFileAbsolute(std.testing.io, trace_path, .{});
    defer file.close(std.testing.io);
    const trace = try io_mod.readFileToEnd(alloc, &file, 8192);
    defer alloc.free(trace);
    try std.testing.expect(std.mem.find(u8, trace, "event=web_search_denied") != null);
    try std.testing.expect(std.mem.find(u8, trace, "tool_name=WebSearch") != null);
    try std.testing.expect(std.mem.find(u8, trace, "query=latest AI_GATEWAY_API_KEY=[redacted] news") != null);
    try std.testing.expect(std.mem.find(u8, trace, "secret-value") == null);
    try std.testing.expect(std.mem.find(u8, trace, "result body") == null);
}

fn expectPermissionDeniedBody(body: []const u8, tool_name: []const u8, reason: core_types.ToolPermissionDenialReason) !void {
    try std.testing.expect(tool_result_errors.isToolPermissionDeniedOutput(body));
    var parsed = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, body, .{});
    defer parsed.deinit();

    const error_obj = parsed.value.object.get("error").?.object;
    try std.testing.expectEqualStrings("tool_permission_denied", error_obj.get("type").?.string);
    try std.testing.expectEqualStrings(tool_name, error_obj.get("tool_name").?.string);
    try std.testing.expectEqualStrings(@tagName(reason), error_obj.get("reason").?.string);
    try std.testing.expect(error_obj.get("denied").?.bool);
}

test "ToolResult deinit frees owned success and failure bodies" {
    var ok = ToolResult{ .success = try std.testing.allocator.dupe(u8, "ok") };
    ok.deinit(std.testing.allocator);

    var err = ToolResult{ .failure = try std.testing.allocator.dupe(u8, "err") };
    err.deinit(std.testing.allocator);
}
test "DispatchContext has no goal view, cron runtime or turn stop sink by default" {
    const ctx = DispatchContext{ .allocator = std.testing.allocator };

    try std.testing.expect(ctx.goal == null);
    try std.testing.expect(ctx.cron == null);
    try std.testing.expect(ctx.turn_stop_sink == null);
}

test "dispatch reports the turn stop of a completed goal to the turn stop sink" {
    const alloc = std.testing.allocator;
    var state: goal_state.State = .{};
    defer state.deinit(alloc);
    _ = try state.create(alloc, 0, "ship it", null, false);
    var stop: TurnStop = .{};
    const ctx = DispatchContext{
        .allocator = alloc,
        .execution_authority = .ordinary,
        .goal = .{ .state = &state, .alloc = alloc, .now_ms = 1500 },
        .turn_stop_sink = &stop,
    };
    const registry = Registry{ .tools = &.{goal_tools.update_goal} };
    const call = message.ToolCall{ .id = "call-1", .name = "UpdateGoal", .arguments_json = "{\"status\":\"complete\"}" };

    const dispatched = try dispatchAuthorizedToolCall(ctx, registry, call);
    defer dispatched.deinit(alloc);

    try std.testing.expect(stop.turn);
    try std.testing.expect(stop.batch);
}

test "turn stop sink records no stop for a call that is not a goal tool" {
    var stop: TurnStop = .{ .batch = true, .turn = true };
    const ctx = DispatchContext{ .allocator = std.testing.allocator, .turn_stop_sink = &stop };
    var unused: u8 = 0;
    const NoInput = struct {
        fn deinit(_: *anyopaque, _: Allocator) void {}
    };
    reportTurnStop(ctx, .read_file, .{ .ptr = &unused, .deinit_fn = NoInput.deinit });

    try std.testing.expect(!stop.turn);
    try std.testing.expect(!stop.batch);
}

test "DispatchContext command runner fields default to inactive values" {
    const ctx = DispatchContext{ .allocator = std.testing.allocator };

    try std.testing.expectEqual(permission_gate.PermissionMode.ask, ctx.permission_mode);
    try std.testing.expect(ctx.cancel_flag == null);
    try std.testing.expect(ctx.output_chunk_ctx == null);
    try std.testing.expect(ctx.on_output_chunk == null);
    try std.testing.expect(ctx.command_artifact_dir == null);
    try std.testing.expect(ctx.command_timeout_ms == null);
    try std.testing.expect(ctx.run_command_backend == null);
    try std.testing.expect(ctx.subagent_provider == null);
    try std.testing.expect(ctx.ask_question_ctx == null);
    try std.testing.expect(ctx.ask_question_batch == null);
    try std.testing.expect(!ctx.tool_capabilities.web_search_runtime_ready);
    try std.testing.expectEqual(host.TerminalSupport.unsupported, ctx.tool_capabilities.terminal);
}

test "terminal tool capability facts follow the host support matrix" {
    const os_tags = [_]std.Target.Os.Tag{
        .macos,
        .linux,
        .windows,
        .wasi,
        .freebsd,
        .emscripten,
    };
    for (os_tags) |os_tag| {
        const expected = host.terminalSupportForOs(os_tag);
        const capabilities = ToolCapabilities.for_host(host.nativeForOs(os_tag));
        try std.testing.expectEqual(expected, capabilities.terminal);
        try std.testing.expectEqual(
            expected.isSupported(),
            capabilities.terminalAvailable(),
        );
    }
}
