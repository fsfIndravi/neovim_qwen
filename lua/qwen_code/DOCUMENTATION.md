# Qwen Code Plugin Documentation

## Functions

### `M.setup(opts)`

Initializes the plugin with the provided options.

Parameters:
- `opts` (table, optional): Configuration options
  - `qwen_cli_path` (string): Path to the Qwen CLI command (default: 'qwen')
  - `disable_keymaps` (boolean): Whether to disable default key mappings (default: false)

### `M.view_diffs()`

Displays file differences made by Qwen Code in a new split window.

### `M.create_checkpoint(name)`

Creates a checkpoint of the current state.

Parameters:
- `name` (string, optional): Name for the checkpoint (auto-generated if not provided)

### `M.restore_checkpoint(name)`

Restores from a checkpoint.

Parameters:
- `name` (string, optional): Name of the checkpoint to restore from (prompts if not provided)

### `M.list_checkpoints()`

Returns a list of available checkpoints.

### `M.send_visual_selection_to_qwen()`

Sends the current visual selection to Qwen with a user-editable buffer.

### `M.branch_chat(name)`

Creates a new chat branch.

Parameters:
- `name` (string, optional): Name for the chat branch (auto-generated if not provided)

### `M.switch_chat_branch(name)`

Switches to a different chat branch.

Parameters:
- `name` (string, optional): Name of the chat branch to switch to (prompts if not provided)

### `M.list_chat_branches()`

Returns a list of available chat branches.

### `M.branch_from_checkpoint(checkpoint_name)`

Creates a new chat branch from a specific checkpoint.

Parameters:
- `checkpoint_name` (string, optional): Name of the checkpoint to create the branch from (prompts if not provided)

### `M.create_checkpoint_and_branch(checkpoint_name, branch_name)`

Restores from a checkpoint and creates a new chat branch.

Parameters:
- `checkpoint_name` (string): Name of the checkpoint to restore from
- `branch_name` (string): Name for the new chat branch

### `M.select_branch()`

Shows a list of available chat branches for selection and switches to the chosen one.

### `M.toggle_qwen_chat()`

Toggles a terminal window running Qwen chat in the current project directory.