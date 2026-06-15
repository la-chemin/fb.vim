" ============================================================================
" Plugin: FileBrowserPopup (Ultimate Robust Version)
" Description: Pure Vim file finder with scrolling and layout safety
" ============================================================================

if exists('g:loaded_filebrowser_popup') || !exists('*popup_create') || !exists('*timer_start')
    finish
endif
let g:loaded_filebrowser_popup = 1

" 全局状态存储
let s:all_files = []        " 异步收集的所有文件（主缓存，均为相对路径）
let s:matched_files = []    " 过滤后的文件列表
let s:input_str = ''        " 用户输入的搜索字符串
let s:selected_idx = 0      " 当前选中的文件索引（从0开始）
let s:win_id = 0            " 弹窗的 window ID

" 异步扫描专用状态
let s:scan_timer = v:null   " 定时器 ID
let s:dir_queue = []        " 待扫描的目录队列

" --- 核心函数：打开/切换文件选择器 ---
function! FileBrowserPopup() abort
    " Toggle 效果：如果弹窗已经打开，再次触发则直接安全关闭它
    if s:win_id > 0 && winbufnr(s:win_id) != -1
        call s:cleanup_scan()
        call popup_close(s:win_id, 'cancel')
        let s:win_id = 0
        return
    endif

    " 1. 初始化状态变量
    let s:all_files = []
    let s:matched_files = []
    let s:input_str = ''
    let s:selected_idx = 0
    let s:dir_queue = ['.']

    " 2. 创建弹窗（激活原生 cursorline 高亮，配合光标移动实现自动滚动滚动条）
    let s:win_id = popup_create([], {
        \ 'title': ' File Browser: ',
        \ 'line': &lines / 4,
        \ 'col': &columns / 4,
        \ 'minwidth': &columns / 2,
        \ 'maxwidth': &columns / 2,
        \ 'minheight': 15,
        \ 'maxheight': 15,
        \ 'border': [],
        \ 'borderchars': ['-', '|', '-', '|', '+', '+', '+', '+'],
        \ 'mapping': 0,
        \ 'cursorline': 1,
        \ 'filter': function('s:popup_filter'),
        \ 'callback': function('s:popup_callback'),
        \ })

    " 3. 启动纯 Vim 异步定时器扫描
    let s:scan_timer = timer_start(5, function('s:on_scan_tick'), {'repeat': -1})

    " 4. 首次渲染
    call s:refresh_popup()
endfunction

" --- 纯 Vim 异步核心：广度优先目录扫描 ---
function! s:on_scan_timer_tick(...) abort
    if s:win_id == 0 || winbufnr(s:win_id) == -1
        call s:cleanup_scan()
        return
    endif

    let l:work_limit = 30
    while !empty(s:dir_queue) && l:work_limit > 0
        let l:work_limit -= 1
        let l:curr_dir = remove(s:dir_queue, 0)

        try
            let l:items = readdir(l:curr_dir)
        catch
            continue
        endtry

        for l:item in l:items
            if l:item =~ '^\.' | continue | endif
            let l:rel_path = (l:curr_dir == '.') ? l:item : l:curr_dir . '/' . l:item

            if isdirectory(l:rel_path)
                call add(s:dir_queue, l:rel_path)
            else
                call add(s:all_files, l:rel_path)
                if s:input_str == '' || l:rel_path =~? s:input_str
                    call add(s:matched_files, l:rel_path)
                endif
            endif
        endfor
    endwhile

    call s:refresh_popup()

    if empty(s:dir_queue)
        call s:cleanup_scan()
        if s:win_id > 0 && winbufnr(s:win_id) != -1
            call popup_setoptions(s:win_id, {'title': ' File Browser: ' . len(s:all_files) . ' files '})
        endif
    endif
endfunction

function! s:on_scan_tick(timer) abort
    call s:on_scan_timer_tick()
endfunction

" --- 安全清理定时器 ---
function! s:cleanup_scan() abort
    if s:scan_timer isnot v:null
        call timer_stop(s:scan_timer)
        let s:scan_timer = v:null
    endif
    let s:dir_queue = []
endfunction

" --- 辅助函数：刷新弹窗内容与光标视口 ---
function! s:refresh_popup() abort
    let l:total = len(s:matched_files)
    
    " 修正选中索引边界
    if l:total == 0
        let s:selected_idx = 0
    elseif s:selected_idx >= l:total
        let s:selected_idx = l:total - 1
    elseif s:selected_idx < 0
        let s:selected_idx = 0
    endif

    let l:lines = []
    let l:status = (s:scan_timer isnot v:null) ? ' [...]' : ' [' . l:total . '/' . len(s:all_files) . ']'
    call add(l:lines, '> Search: ' . s:input_str . l:status)
    call add(l:lines, repeat('-', &columns / 2))

    if l:total == 0
        call add(l:lines, '  [ No matches ]')
    else
        for l:i in range(l:total)
            call add(l:lines, '  ' . s:matched_files[l:i])
        endfor
    endif

    " 铺设最新文本
    call popup_settext(s:win_id, l:lines)

    " 让虚拟视口跟随光标移动（引发滚动条自动上下滑动）
    " 第一行 Pattern 和第二行分隔线固定不可选，文件列表从第 3 行开始
    if l:total > 0
        let l:target_line = s:selected_idx + 3
        call win_execute(s:win_id, 'call cursor(' . l:target_line . ', 1) ')
    else
        call win_execute(s:win_id, 'call cursor(1, 1)')
    endif
endfunction

" --- 核心过滤器：终极按键流防火墙 ---
function! s:popup_filter(winid, key) abort
    " 1. 建立方向键防火墙：直接拦截并吞掉它们（防止混入字符输入）
    if  a:key == "\<Left>" || a:key == "\<Right>"
        return 1
    endif
    if a:key =~ "^\<.*>$" && a:key != "\<C-n>" && a:key != "\<C-p>" && a:key != "\<CR>" && a:key != "\<BS>" && a:key != "\<C-h>" && a:key != "\<Esc>" && a:key != "\<C-c>"
        return 1 
    endif

    " 2. 捕获 Ctrl-n / Ctrl-p 进行上下选择
    if a:key == "\<C-n>" || a:key == "\<Down>"
        let s:selected_idx += 1
        call s:refresh_popup()
        return 1
    endif

    if a:key == "\<C-p>" || a:key == "\<Up>"
        let s:selected_idx -= 1
        call s:refresh_popup()
        return 1
    endif

    " 3. 回车确认
    if a:key == "\<CR>"
        if !empty(s:matched_files)
            let g:filebrowser_selected = s:matched_files[s:selected_idx]
        else
            let g:filebrowser_selected = ''
        endif
        call popup_close(a:winid, 'accept')
        return 1
    endif

    " 4. 取消退出
    if a:key == "\<Esc>" || a:key == "\<C-c>"
        call popup_close(a:winid, 'cancel')
        return 1
    endif

    " 5. 多字节安全退格
    if a:key == "\<BS>" || a:key == "\<C-h>"
        let l:char_len = strcharlen(s:input_str)
        if l:char_len > 0
            let s:input_str = strcharpart(s:input_str, 0, l:char_len - 1)
            let s:matched_files = filter(copy(s:all_files), 'v:val =~? s:input_str')
            let s:selected_idx = 0
            call s:refresh_popup()
        endif
        return 1
    endif

    " 6. 字符录入（j, k 会在这里被捕获为纯字符，方向键因上方拦截绝不会流入这里）
    if a:key =~ '^[[:print:]]$' || len(a:key) > 1
        let s:input_str .= a:key
        let s:matched_files = filter(copy(s:all_files), 'v:val =~? s:input_str')
        let s:selected_idx = 0 
        call s:refresh_popup()
        return 1
    endif

    return 1
endfunction

" --- 回调函数：打开所选文件 ---
function! s:popup_callback(winid, result) abort
    call s:cleanup_scan()
    if a:result == 'accept' && exists('g:filebrowser_selected') && g:filebrowser_selected != ''
        execute 'edit ' . fnameescape(g:filebrowser_selected)
        unlet g:filebrowser_selected
    endif
    let s:win_id = 0
endfunction

" --- 用户命令与快捷键映射 ---
command! FileBrowser call FileBrowserPopup()

" 绑定 Ctrl-p 在 Normal 模式下唤起此弹窗
nnoremap <C-p> :FileBrowser<CR>
