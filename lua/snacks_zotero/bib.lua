-- (Crudely) Locates the bibliography

local M = {}

M.quarto = {}
M.tex = {}
M['quarto.cached_bib'] = nil

M.locate_quarto_bib = function()
  if M['quarto.cached_bib'] then
    return M['quarto.cached_bib']
  end
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  for _, line in ipairs(lines) do
    local location = string.match(line, [[bibliography:[ "']*(.+)["' ]*]])
    if location then
      M['quarto.cached_bib'] = location
      return M['quarto.cached_bib']
    end
  end
  -- no bib locally defined
  -- test for quarto project-wide definition
  local fname = vim.api.nvim_buf_get_name(0)

  -- Iterate up the directory tree to find the _quarto.yml file
  local function find_quarto_root(start_path)
    local current = vim.fn.fnamemodify(start_path, ':p:h')
    local previous = nil
    while current ~= previous do
      local config_file = current .. '/_quarto.yml'
      if vim.fn.filereadable(config_file) == 1 then
        return current
      end
      previous = current
      current = vim.fn.fnamemodify(current, ':h')
    end
    return nil
  end

  local root = find_quarto_root(fname)
  if root then
    local file = root .. '/_quarto.yml'
    for line in io.lines(file) do
      local location = string.match(line, [[bibliography:[ "']*(.+)["' ]*]])
      if location then
        M['quarto.cached_bib'] = location
        return M['quarto.cached_bib']
      end
    end
  end
end

local function resolve_includes(file_path, resolved_lines)
  local lines = vim.fn.readfile(file_path)
  for _, line in ipairs(lines) do
    local include_path = string.match(line, '^include::(.-)%[%]$')
    if include_path then
      local full_path = vim.fn.fnamemodify(include_path, ':p')
      resolve_includes(full_path, resolved_lines)
    else
      table.insert(resolved_lines, line)
    end
  end
end

M.locate_asciidoc_bib = function()
  if M['asciidoc.cached_bib'] then
    return M['asciidoc.cached_bib']
  end

  local current_file = vim.fn.expand '%:p'
  local resolved_lines = {}
  resolve_includes(current_file, resolved_lines)

  local temp_file = vim.fn.tempname()
  vim.fn.writefile(resolved_lines, temp_file)

  for _, line in ipairs(resolved_lines) do
    local location = string.match(line, [[:bibliography-database:[ "']*(.+)["' ]*]])
    if location then
      M['asciidoc.cached_bib'] = location
      return M['asciidoc.cached_bib']
    end
    local location = string.match(line, [[:bibtex-file:[ "']*(.+)["' ]*]])
    if location then
      M['asciidoc.cached_bib'] = location
      return M['asciidoc.cached_bib']
    end
  end

  -- no bib locally defined, default to `references.bib`
  return 'references.bib'
end

local function locate_tex_bib_of_file(tex_file, recur_depth)
  -- 1. Check if bibliography is included in this file
  local tex_file_dir = vim.fn.fnamemodify(tex_file, ':h')
  local tex_lines = vim.fn.readfile(tex_file)
  for _, line in ipairs(tex_lines) do
    -- ignore commented bibliography
    local comment = string.match(line, '^%%')
    if not comment then
      local location = string.match(line, [[\bibliography{[ "']*([^'"\{\}]+)["' ]*}]])
      if location then
        return tex_file_dir .. '/' .. location .. '.bib'
      end
      -- checking for biblatex
      location = string.match(line, [[\addbibresource{[ "']*([^'"\{\}]+)["' ]*}]])
      if location then
        -- addbibresource optionally allows you to add .bib
        return tex_file_dir .. '/' .. location:gsub('.bib', '') .. '.bib'
      end
    end
  end

  -- 2. Check if this is the main tex file, i.e. it contains \begin{document} and \end{document}, if not, recurse to the file that includes this one
  for _, line in ipairs(tex_lines) do
    -- stop searching if we hit begin or end document
    local begin_doc = string.match(line, [[\begin{document}]])
    local end_doc = string.match(line, [[\end{document}]])
    if begin_doc or end_doc then
      if begin_doc and end_doc then
        return tex_file_dir .. '/references.bib'
      end
      print('Warning: Found only one of \\begin{document} or \\end{document} in ' .. tex_file)
    end
  end

  -- 3. Prevent infinite recursion
  if recur_depth >= 20 then
    print('Warning: Reached maximum recursion depth (' .. recur_depth .. ') while searching for bibliography in TeX files. Current file: ' .. tex_file)
    return nil
  end

  -- If no bib include was found in current file, try to find the main tex file (asssuming project is in git repo),
  -- searching backwards for include until we hit begin/end `document`.
  -- Then do the same as above to extract the file, or default to `references.bib` in the root repo dir
  local root_dir = vim.fn.systemlist('git rev-parse --show-toplevel 2>/dev/null')[1]
  if not root_dir or root_dir == '' then
    root_dir = tex_file_dir
  end
  local tex_files = vim.fn.systemlist('find ' .. root_dir .. ' -type f -name "*.tex"')
  for _, new_tex_file in ipairs(tex_files) do
    local new_tex_file_dir = vim.fn.fnamemodify(tex_file, ':h')
    local relative_path = vim.fn.systemlist('realpath --relative-to=' .. vim.fn.shellescape(new_tex_file_dir) .. ' ' .. vim.fn.shellescape(tex_file))[1]
    if not relative_path or relative_path == '' or string.match(relative_path, '^%.%./') then
      goto continue
    end

    local basename_noextension = vim.fn.fnamemodify(relative_path, ':r')
    local new_tex_lines = vim.fn.readfile(new_tex_file)
    for _, line in ipairs(new_tex_lines) do
      local include = string.match(line, [[\input{[ "']*([^'"\{\}]+)["' ]*}]])
      if include and include == basename_noextension then
        local reference_location = locate_tex_bib_of_file(new_tex_file, recur_depth + 1)
        if reference_location then
          return reference_location
        end
      end
    end
    ::continue::
  end

  return nil
end

M.locate_tex_bib = function()
  local tex_file = vim.fn.expand('%:p')
  local bib_file = locate_tex_bib_of_file(tex_file, 0)
  if bib_file then
    return bib_file
  end
  return vim.fn.fnamemodify(tex_file, ':h') .. '/references.bib'
end

M.locate_typst_bib = function()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  for _, line in ipairs(lines) do
    local location = line:match('^#bibliography%((.+)%)')
    if location then
      return location:sub(2, -2)
    end
  end
  return 'references.bib'
end

M.locate_org_bib = function()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  for _, line in ipairs(lines) do
    local location = line:match('#%+BIBLIOGRAPHY:%s*(.+)') or line:match('#%+bibliography:%s*(.+)')
    if location then
      return location
    end
  end
  return 'references.bib'
end

M.entry_to_bib_entry = function(entry)
  local bib_entry = '@'
  local item = entry.value
  local citekey = item.citekey or ''
  bib_entry = bib_entry .. (item.itemType or '') .. '{' .. citekey .. ',\n'
  for k, v in pairs(item) do
    if k == 'creators' then
      bib_entry = bib_entry .. '  author = {'
      local author = ''
      for _, creator in ipairs(v) do
        author = author .. (creator.lastName or '') .. ', ' .. (creator.firstName or '') .. ' and '
      end
      -- remove trailing ' and '
      author = string.sub(author, 1, -6)
      bib_entry = bib_entry .. author .. '},\n'
    elseif k ~= 'citekey' and k ~= 'itemType' and k ~= 'attachment' and type(v) == 'string' then
      bib_entry = bib_entry .. '  ' .. k .. ' = {' .. v .. '},\n'
    end
  end
  bib_entry = bib_entry .. '}\n'
  return bib_entry
end

---Lightweight syntactic check for a single bibtex entry. Catches the common
---ways a bib entry can break biber/bibtex compilation:
---  - unbalanced braces
---  - missing/malformed citekey
---  - non-numeric `year` field (e.g. ' ¿? ', 'n.d.', 'forthcoming')
---  - non-ASCII characters left raw in any field value
---@param text string The serialized bib entry
---@return boolean ok, string[] errors
M.validate_bib_entry = function(text)
  local errors = {}

  -- 1. balanced braces overall
  local depth = 0
  local saw_negative = false
  for i = 1, #text do
    local c = text:byte(i)
    if c == 0x7B then           -- '{'
      depth = depth + 1
    elseif c == 0x7D then       -- '}'
      depth = depth - 1
      if depth < 0 and not saw_negative then
        table.insert(errors, 'unbalanced closing brace')
        saw_negative = true
      end
    end
  end
  if depth ~= 0 and not saw_negative then
    table.insert(errors, ('unbalanced braces (final depth = %d)'):format(depth))
  end

  -- 2. citekey
  local citekey = text:match('^@%w+{([^,]*),')
  if not citekey or citekey == '' then
    table.insert(errors, 'missing or malformed citekey')
  elseif not citekey:match('^[%w][%w_:%.%-]*$') then
    table.insert(errors, 'citekey contains invalid characters: "' .. citekey .. '"')
  end

  -- 3. year must be empty, a 4-digit number, or 4 digits + a single letter
  local year_val = text:match('\n%s*year%s*=%s*{([^}]*)}')
  if year_val and year_val ~= '' then
    if not year_val:match('^%s*%d%d%d%d[a-zA-Z]?%s*$') then
      table.insert(errors, 'invalid year value: "' .. year_val .. '"')
    end
  end

  -- 4. raw non-ASCII bytes in any field value. biber+pdflatex (without
  --    inputenc/utf8) chokes on these; biber + lualatex tolerates them but
  --    the placeholder ' ¿? ' falls through here too.
  for k, v in text:gmatch('\n%s*(%w+)%s*=%s*{([^}]*)}') do
    if v:match('[\128-\255]') then
      table.insert(errors, ('field "%s" contains non-ASCII characters: "%s"'):format(k, v))
    end
  end

  return #errors == 0, errors
end

return M
