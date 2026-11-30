-- Google Messages pour SandFly : actions sur chaque conversation de la liste.
-- Adaptation du script Talk Forward de Thomas.

local manifest = {
  id = 'thomas.google-messages-fr',
  name = 'Google Messages : actions de conversation',
  version = '1.0',
  author = 'Thomas Zimmer',
  description = "Ajoute au menu Actions de chaque conversation : épingler, lu ou non lu, archiver, suspendre, bloquer, ajouter un contact, supprimer.",
  minApiVersion = 6,
  testedApiVersion = 6,
  apps = { 'com.google.android.apps.messaging' },
  permissions = { 'screen', 'actions', 'speech', 'input' },
}

-- ===== Outils communs =====
local function essayer(f, ...)
  local ok, r = pcall(f, ...)
  if ok then return r end
  sf.log.debug('erreur : ' .. tostring(r))
  return nil
end
local function trouver_tout(q, n) return essayer(sf.screen.findAll, q, n) or {} end
local function dire(t) essayer(sf.speak, t, { interrupt = true }) end
local function cliquable(item)
  local courant = item
  for _ = 1, 5 do
    if not courant then return nil end
    if courant.clickable then return courant end
    courant = courant:parent()
  end
  return nil
end
local function cliquer(item)
  if essayer(item.click, item) then return true end
  return essayer(item.tap, item) == true
end
local function id_court(item) return (item and item.id or ''):match('[^/]*$') end

local LIGNE = 'swipeableContainer'

local function ligne_de(item)
  local courant = item
  for _ = 1, 5 do
    if not courant then return nil end
    if id_court(courant) == LIGNE then return courant end
    courant = courant:parent()
  end
  return nil
end

-- Les identifiants sont fiables ; les textes ne comptent que hors des conversations.
local function localiser(requetes)
  for _, q in ipairs(requetes) do
    for _, item in ipairs(trouver_tout(q, 10)) do
      if q.id or not ligne_de(item) then return cliquable(item) or item end
    end
  end
  return nil
end

-- menu = true : l'entrée se trouve directement dans « Plus d'options ».
local ACTIONS = {
  { titre = 'Épingler ou désépingler', requetes = {
    { id = 'action_pin_to_top' },
    { contentDescription = 'Pin' }, { contentDescription = 'Unpin' },
    { textContains = 'Épingler' }, { textContains = 'Désépingler' } } },
  { titre = 'Marquer lu ou non lu', requetes = {
    { id = 'action_mark_as_read' }, { id = 'action_mark_as_unread' },
    { textContains = 'Marquer comme lu' }, { textContains = 'Marquer comme non lu' },
    { textContains = 'Mark as read' }, { textContains = 'Mark as unread' } } },
  { titre = 'Archiver', requetes = {
    { id = 'action_archive' },
    { textContains = 'Archiver' }, { textContains = 'Désarchiver' },
    { contentDescription = 'Archive' }, { contentDescription = 'Unarchive' } } },
  { titre = 'Suspendre les notifications', requetes = {
    { id = 'action_snooze' },
    { textContains = 'Suspendre' }, { textContains = 'Mettre en pause' },
    { contentDescription = 'Snooze' } } },
  { titre = 'Bloquer', menu = true, requetes = {
    { textContains = 'Bloquer' }, { text = 'Block' } } },
  { titre = 'Ajouter un contact', menu = true, requetes = {
    { text = 'Ajouter un contact' }, { text = 'Add contact' } } },
  { titre = 'Supprimer la conversation', requetes = {
    { id = 'action_delete' },
    { textContains = 'Supprimer' }, { contentDescription = 'Delete' } } },
}

local PLUS = { { contentDescription = "Plus d'options" }, { contentDescription = 'More options' } }
local FERMER = { { id = 'action_mode_close_button' } }

local function abandonner(action)
  dire(action.titre .. ', non disponible')
  -- Quitte le mode sélection pour que la liste fonctionne à nouveau normalement.
  local fermer = localiser(FERMER)
  if fermer then cliquer(fermer) end
end

local function executer(ligne, action)
  local fraiche = essayer(ligne.refresh, ligne) or ligne
  if not essayer(fraiche.longClick, fraiche) then
    dire('Impossible de sélectionner la conversation')
    return
  end
  local debut = sf.clock()
  local menu_ouvert = false
  while sf.clock() - debut < 5000 do
    sf.sleep(150)
    if menu_ouvert or not action.menu then
      local cible = localiser(action.requetes)
      if cible then
        if not cliquer(cible) then abandonner(action) end
        return
      end
    end
    -- La barre est affichée mais l'action n'y est pas : elle est dans « Plus d'options ».
    if not menu_ouvert and (action.menu or sf.clock() - debut >= 900) then
      local plus = localiser(PLUS)
      if plus and cliquer(plus) then menu_ouvert = true end
    end
  end
  abandonner(action)
end

sf.onActions(function(item)
  local ligne = ligne_de(item)
  if not ligne then return nil end
  local liste = {}
  for _, action in ipairs(ACTIONS) do
    liste[#liste + 1] = {
      title = action.titre,
      first = true,
      run = function()
        sf.sleep(300) -- laisse le menu se fermer
        executer(ligne, action)
      end,
    }
  end
  return liste
end)
