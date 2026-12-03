" Small models often misread bare ISO codes (e.g. 'ko' produced Chinese with
" gemma3:4b), so common codes are spelled out in the prompt. Anything not in
" the table is passed through as-is, so full names like 'Korean' still work.
let s:language_names = {
      \ 'ar': 'Arabic', 'de': 'German', 'en': 'English', 'es': 'Spanish',
      \ 'fr': 'French', 'hi': 'Hindi', 'id': 'Indonesian', 'it': 'Italian',
      \ 'ja': 'Japanese', 'ko': 'Korean', 'nl': 'Dutch', 'pt': 'Portuguese',
      \ 'ru': 'Russian', 'th': 'Thai', 'tr': 'Turkish', 'vi': 'Vietnamese',
      \ 'zh': 'Chinese',
      \ }

function! s:LanguageName(lang) abort
  return get(s:language_names, tolower(a:lang), a:lang)
endfunction

function! ollama_translate#BuildRequest(text, target_lang, model) abort
  let prompt = 'Translate the following text into ' . s:LanguageName(a:target_lang)
        \ . ". Output only the translated text, with no explanations"
        \ . " and no markdown code fences. Keep the original line breaks:"
        \ . " one output line for each input line, so the translation can be"
        \ . " read side by side with the source.\n\n" . a:text
  let payload = {
        \ 'model': a:model,
        \ 'prompt': prompt,
        \ 'stream': v:false,
        \ }
  return json_encode(payload)
endfunction

function! ollama_translate#ParseResponse(json_str) abort
  try
    let decoded = json_decode(a:json_str)
  catch
    return {'ok': 0, 'error': 'Failed to parse Ollama response: ' . v:exception}
  endtry

  " curl runs without -f, so HTTP error responses arrive here as
  " {"error": "..."} bodies (e.g. "model 'x' not found").
  if type(decoded) == v:t_dict && type(get(decoded, 'error', v:null)) == v:t_string
    return {'ok': 0, 'error': decoded.error}
  endif

  if type(decoded) != v:t_dict
        \ || !has_key(decoded, 'response')
        \ || type(decoded.response) != v:t_string
    return {'ok': 0, 'error': 'Unexpected response format from Ollama'}
  endif

  return {'ok': 1, 'text': decoded.response}
endfunction

function! ollama_translate#BuildCurlArgv(host, payload) abort
  return ['curl', '-sS', '-X', 'POST', a:host . '/api/generate', '-d', a:payload]
endfunction

" Explicit leftabove/rightbelow modifiers make placement independent of the
" user's 'splitright'/'splitbelow' settings.
let s:split_commands = {
      \ 'right': 'rightbelow vnew',
      \ 'left': 'leftabove vnew',
      \ 'below': 'rightbelow new',
      \ 'above': 'leftabove new',
      \ }

function! ollama_translate#SplitCommand(placement) abort
  return get(s:split_commands, a:placement, s:split_commands.right)
endfunction

let s:job_output = []
let s:source_filetype = ''
let s:timer = -1
let s:active_job = v:null
let s:timed_out = 0

function! ollama_translate#Translate() abort
  if s:active_job != v:null && job_status(s:active_job) ==# 'run'
    echo 'Ollama translate: a translation is already in progress'
    return
  endif

  let text = join(getline(1, '$'), "\n")
  let target_lang = get(g:, 'ollama_translate_target_lang', 'ko')
  let model = get(g:, 'ollama_translate_model', 'llama3.1')
  let host = get(g:, 'ollama_translate_host', 'http://localhost:11434')
  let timeout_ms = get(g:, 'ollama_translate_timeout_ms', 60000)

  let payload = ollama_translate#BuildRequest(text, target_lang, model)
  let argv = ollama_translate#BuildCurlArgv(host, payload)

  let s:job_output = []
  " Captured now: by the time the response arrives the user may have
  " switched to another buffer.
  let s:source_filetype = &filetype
  let s:timed_out = 0
  echo 'Translating via Ollama...'

  let job = job_start(argv, {
        \ 'out_cb': function('s:OnOllamaOut'),
        \ 'close_cb': function('s:OnOllamaClose'),
        \ })
  if job_status(job) ==# 'fail'
    echohl ErrorMsg
    echomsg 'Ollama translate: failed to start curl'
    echohl None
    return
  endif
  let s:active_job = job
  let s:timer = timer_start(timeout_ms, function('s:OnOllamaTimeout', [job]))
endfunction

function! s:OnOllamaOut(channel, msg) abort
  call add(s:job_output, a:msg)
endfunction

function! s:OnOllamaTimeout(job, timer) abort
  if job_status(a:job) ==# 'run'
    let s:timed_out = 1
    call job_stop(a:job)
    echohl ErrorMsg
    echomsg 'Ollama translate: timed out waiting for a response'
    echohl None
  endif
endfunction

function! s:OnOllamaClose(channel) abort
  call timer_stop(s:timer)

  if s:timed_out
    let s:timed_out = 0
    return
  endif

  let job = ch_getjob(a:channel)
  let status = job_info(job).exitval

  if status != 0
    echohl ErrorMsg
    echomsg 'Ollama translate: request failed (curl exit code ' . status . ')'
    echohl None
    return
  endif

  let result = ollama_translate#ParseResponse(join(s:job_output, "\n"))
  if !result.ok
    echohl ErrorMsg
    echomsg 'Ollama translate: ' . result.error
    echohl None
    return
  endif

  call ollama_translate#ShowTranslation(result.text, s:source_filetype,
        \ get(g:, 'ollama_translate_split', 'right'),
        \ get(g:, 'ollama_translate_scrollbind', 1))
endfunction

" scrollbind aligns windows by line number, so it only lines up as long as
" the model keeps the line structure (the prompt asks it to).
function! ollama_translate#ShowTranslation(text, filetype, placement, bind) abort
  let source_win = win_getid()
  let source_view = winsaveview()
  execute ollama_translate#SplitCommand(a:placement)
  setlocal buftype=nofile bufhidden=wipe noswapfile
  call setline(1, split(a:text, "\n"))
  " Set after the content is in place so filetype plugins see the text.
  if a:filetype !=# ''
    let &l:filetype = a:filetype
  endif
  normal! gg

  if a:bind
    " Start at the source's scroll/cursor position: scrollbind preserves
    " whatever offset exists when it is turned on. (Not :syncbind, which
    " was found to desync the windows on the next scroll.)
    call winrestview({'topline': source_view.topline, 'lnum': source_view.lnum, 'col': 0})
    setlocal scrollbind cursorbind
    call win_execute(source_win, 'setlocal scrollbind cursorbind')
    " The source window would otherwise stay bound after the translation is
    " closed (bufhidden=wipe fires BufWipeout on close).
    execute 'autocmd BufWipeout <buffer> ++once call s:Unbind(' . source_win . ')'
  endif
endfunction

function! s:Unbind(win_id) abort
  if win_id2win(a:win_id) > 0
    call win_execute(a:win_id, 'setlocal noscrollbind nocursorbind')
  endif
endfunction
