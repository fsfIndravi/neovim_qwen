" qwen_code.vim - Plugin file for Qwen Code CLI integration
" This file ensures the plugin is loaded properly

if exists('g:loaded_qwen_code') | finish | endif
let g:loaded_qwen_code = 1

" Initialize the plugin with configuration
" Users can set g:qwen_code_config to pass options to setup()
if !exists('g:qwen_code_config')
  let g:qwen_code_config = {}
endif

lua require('qwen_code').setup(vim.g.qwen_code_config)

" vim: ts=2 sts=2 sw=2 et
