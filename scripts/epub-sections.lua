-- Namespace headings by their source chapter. Pandoc's global duplicate suffixes
-- are not stable cross-chapter links; assign local identifiers before splitting.
function Pandoc(doc)
  local chapter = ''
  local seen = {}
  local destinations = {}
  doc = doc:walk({Header = function(h)
    if h.level == 1 then
      chapter = h.identifier
      seen = {}
    else
      -- Reparse the heading alone to obtain Pandoc's local automatic identifier.
      local heading = pandoc.read(string.rep('#', h.level) .. ' ' .. pandoc.utils.stringify(h.content), 'markdown')
      local id = heading.blocks[1].identifier
      local count = seen[id] or 0
      seen[id] = count + 1
      if count > 0 then id = id .. '-' .. count end
      h.identifier = chapter .. '--' .. id
      destinations[h.identifier] = true
    end
    return h
  end})

  -- A chapter's contents links can precede the headings they name.
  chapter = ''
  return doc:walk({
    traverse = 'topdown',
    Header = function(h)
      if h.level == 1 then chapter = h.identifier end
    end,
    Link = function(link)
      local fragment = link.target:match('^#(.+)$')
      if not fragment then return end
      local qualified = chapter .. '--' .. fragment
      if destinations[qualified] then
        link.target = '#' .. qualified
        return link
      end
    end
  })
end
