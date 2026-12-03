# ollama-translate.vim

Vim plugin that sends the current buffer's full text to a local Ollama
instance for translation and shows the result in a new split buffer.

## Requirements

- Vim 8+ (uses `job_start`/`timer_start`)
- `curl` on your `$PATH`
- A locally running [Ollama](https://ollama.com) server with a model pulled,
  e.g.:
  ```bash
  ollama pull llama3.1
  ollama serve
  ```

## Setup

Install with your plugin manager of choice, e.g. with
[vim-plug](https://github.com/junegunn/vim-plug):

```vim
Plug 'neochoon/ollama-translate.vim'
```

Optionally override the defaults in your `vimrc`:

```vim
let g:ollama_translate_host = 'http://localhost:11434'
let g:ollama_translate_model = 'llama3.1'
let g:ollama_translate_target_lang = 'ko'
let g:ollama_translate_timeout_ms = 60000
let g:ollama_translate_split = 'right'   " 'right' | 'left' | 'below' | 'above'
let g:ollama_translate_scrollbind = 1    " scroll source and translation together
```

The default model `llama3.1` must be pulled (`ollama pull llama3.1`), or set
`g:ollama_translate_model` to a model you already have (`ollama list`).

`g:ollama_translate_target_lang` accepts a common language code (`ko`, `ja`,
`zh`, `en`, `fr`, ...), which is spelled out as the language name in the
prompt, or any language name directly (e.g. `'Brazilian Portuguese'`).

## Usage

Press `<leader>tr` (or run `:OllamaTranslate`) in any buffer. The whole
buffer is sent to Ollama for translation; the result opens in a new
scratch split (to the right of the source by default, regardless of your
`splitright` setting; see `g:ollama_translate_split`) with the source
buffer's filetype, so syntax highlighting matches. The two windows scroll
and move the cursor together (`scrollbind`/`cursorbind`) until you close the
translation. Alignment is by line number: the model is asked to keep the
original line breaks, but a model that merges or splits lines will make the
two sides drift apart; set `g:ollama_translate_scrollbind = 0` to turn this
off. Save it yourself with
`:w` if you want to keep it as a file.

On failure (Ollama not running, timeout, unexpected response), an error is
shown on the status line and no split is opened. Errors reported by Ollama
itself, such as `model 'llama3.1' not found`, are shown verbatim.

Note: the entire buffer is sent as-is to the configured
`g:ollama_translate_host` — only point this at a host you trust.

## Development

Run the test suite (fetches vader.vim on first run):

```bash
make test
```
