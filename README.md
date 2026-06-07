# Ffuf MUX
**Ffuf MUX** is a bash script that launches multiple tmux sessions and runs `ffuf_content_discovery.sh` against target URLs.

The tool supports multiple execution strategies:
* **Domain mode** (default): one tmux session per target URL
* **File mode**: one tmux session per target file
* **Split mode**: distribute all discovered targets across a fixed number of tmux sessions

This allows large fuzzing campaigns to be executed and managed efficiently while controlling resource usage.

## Requirements
You need the following programs installed on a Linux terminal:
* `ffuf`
* `tmux`

Optional but recommended:
* [SecLists](https://github.com/danielmiessler/SecLists)

## Installation
1. Clone the repository
2. Make the scripts executable:

```bash
chmod +x ffuf_mux.sh ffuf_content_discovery.sh
```

## Execution Modes

### Domain Mode (Default)
In domain mode, each URL generates its own tmux session.

```bash
./ffuf_mux.sh start
```

**Example:**
```bash
target1.txt
├── https://example1.com
├── https://example2.com
└── https://example3.com
```

Generated sessions:
```bash
ffufmux_files_example1_com_raft-medium-files
ffufmux_dir_example1_com_raft-medium-directories

ffufmux_files_example2_com_raft-medium-files
ffufmux_dir_example2_com_raft-medium-directories

ffufmux_files_example3_com_raft-medium-files
ffufmux_dir_example3_com_raft-medium-directories
```

### File Mode
File mode creates one tmux session per target file and processes all URLs from that file sequentially.

```bash
./ffuf_mux.sh start --session-per file
```

**Example:**
```bash
targets/
├── prod.txt
├── dev.txt
└── staging.txt
```

**Generated sessions:**
```bash
ffufmux_file_files_prod_txt_raft-medium-files
ffufmux_file_dirs_prod_txt_raft-medium-directories

ffufmux_file_files_dev_txt_raft-medium-files
ffufmux_file_dirs_dev_txt_raft-medium-directories

ffufmux_file_files_staging_txt_raft-medium-files
ffufmux_file_dirs_staging_txt_raft-medium-directories
```

Each session runs every URL from the corresponding file sequentially.

This mode is useful when managing thousands of targets while limiting the number of tmux sessions.

### Split Mode
Split mode combines all URLs from all files, removes duplicates, and distributes them evenly across a fixed number of tmux sessions.

```bash
./ffuf_mux.sh start \
  --session-per file \
  --split-into 10
```

**Example:**
```bash
targets/
├── target1.txt
├── target2.txt
├── target3.txt
└── target4.txt
```

If 1,000 unique URLs are found:
```bash
Chunk 0 → 100 URLs
Chunk 1 → 100 URLs
...
Chunk 9 → 100 URLs
```

**Generated sessions:**
```bash
ffufmux_split_files_chunk_0_raft-medium-files
ffufmux_split_files_chunk_1_raft-medium-files
...
ffufmux_split_files_chunk_9_raft-medium-files
...
ffufmux_split_dirs_chunk_0_raft-medium-directories
ffufmux_split_dirs_chunk_1_raft-medium-directories
...
ffufmux_split_dirs_chunk_9_raft-medium-directories
```

Each session processes its assigned URLs sequentially.

### Using Target Files
Create a `targets` directory containing one or more text files:

```bash
targets/
├── target1.txt
├── target2.txt
└── target3.txt
```

**Example content:**
```bash
https://example1.com
https://example2.com
https://example3.com
```

**Launch:**
```bash
./ffuf_mux.sh start
```

**Use a custom targets directory:**
```bash
./ffuf_mux.sh start --targets custom_targets
```

### Direct URL Execution
**Single URL:**
```bash
./ffuf_mux.sh start \
  --url https://example.com
```

**Multiple URLs:**
```bash
./ffuf_mux.sh start \
  --url https://example1.com \
  --url https://example2.com \
  --url https://example3.com
```

When using `--url`, target files are ignored. Each URL creates its own tmux session.

## Wordlists
### Separate File and Directory Discovery

```bash
./ffuf_mux.sh start \
  --files wordlists/files.txt \
  --dirs wordlists/directories.txt
```

Multiple wordlists are supported:

```bash
./ffuf_mux.sh start \
  --files files-small.txt \
  --files files-large.txt \
  --dirs dirs-small.txt \
  --dirs dirs-large.txt
```

Each wordlist creates a separate tmux session.

### Generic Wordlist Mode
Use a generic ffuf wordlist instead of separate file/directory discovery:

```bash
./ffuf_mux.sh start \
  --wordlist wordlists/common.txt
```

Multiple generic wordlists are supported:

```bash
./ffuf_mux.sh start \
  --wordlist common.txt \
  --wordlist api.txt
```

When at least one `--wordlist` is supplied:
* `--files` and `--dirs` are ignored
* Generic fuzzing mode is enabled

### Default Wordlists

If no wordlists are specified:

```bash
/usr/share/seclists/Discovery/Web-Content/raft-medium-files.txt
/usr/share/seclists/Discovery/Web-Content/raft-medium-directories.txt
```

are used automatically.

## Custom Headers
Headers can be specified multiple times:

```bash
./ffuf_mux.sh start \
  --header "Authorization: Bearer TOKEN" \
  --header "X-Forwarded-For: 127.0.0.1"
```

All headers are passed to every `ffuf` execution.

## Optional Parameters

| Parameter                  | Description                                                                 |
| -------------------------- | --------------------------------------------------------------------------- |
| `--targets <dir>`          | Directory containing target files                                           |
| `--url <url>`              | Direct target URL (repeatable)                                              |
| `--session-per domain`     | One tmux session per URL (default)                                          |
| `--session-per file`       | One tmux session per target file                                            |
| `--split-into <n>`         | Split all discovered URLs into `n` sessions (requires `--session-per file`) |
| `--files <wordlist>`       | File discovery wordlist (repeatable)                                        |
| `--dirs <wordlist>`        | Directory discovery wordlist (repeatable)                                   |
| `--wordlist <wordlist>`    | Generic fuzzing wordlist (repeatable)                                       |
| `--header "Header: Value"` | Custom HTTP header (repeatable)                                             |
| `--threads <n>`            | Number of ffuf threads (default: `5`)                                       |
| `--rate <rps>`             | Requests per second (default: `30`)                                         |

## Sessions management
### Pause / Restart Sessions
Pause or resume all running scans:

```bash
./ffuf_mux.sh pause
```

or:

```bash
./ffuf_mux.sh restart
```

The script sends a carriage return (`ENTER`) to all tmux sessions whose name begins with:

```bash
ffufmux_
```

### Kill Sessions
Terminate all running ffufmux sessions:

```bash
./ffuf_mux.sh kill
```

The script kills all tmux sessions whose name begins with:

```bash
ffufmux_
```

## Results
Results are written into the `results/` directory by `ffuf_content_discovery.sh`.

Depending on the selected execution mode and wordlists, multiple output files may be generated per target URL.
