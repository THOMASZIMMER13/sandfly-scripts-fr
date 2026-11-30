-- Volet de notifications (com.android.systemui) pour SandFly.
-- Adaptation du script Talk Forward de Thomas.
-- Les deux actions n'apparaissent dans le menu Actions que si le bouton est réellement présent.

local manifest = {
  id = 'thomas.fermer-notifications-fr',
  name = 'Notifications : tout effacer',
  version = '1.1',
  author = 'Thomas Zimmer',
  description = "Dans le volet de notifications : supprimer toutes les notifications, ou seulement les silencieuses, depuis le menu Actions.",
  minApiVersion = 6,
  testedApiVersion = 6,
  apps = { 'com.android.systemui' },
  permissions = { 'screen', 'actions', 'speech', 'input' },
  commands = {
    { id = 'tout', title = 'Supprimer toutes les notifications' },
    { id = 'silencieuses', title = 'Effacer toutes les notifications silencieuses' },
  },
}

-- ===== Outils communs =====
local function essayer(f, ...)
  local ok, r = pcall(f, ...)
  if ok then return r end
  sf.log.debug('erreur : ' .. tostring(r))
  return nil
end
local function trouver(q) return essayer(sf.screen.find, q) end
local function trouver_tout(q, n) return essayer(sf.screen.findAll, q, n) or {} end
local function dire(t) essayer(sf.speak, t, { interrupt = true }) end
local function attendre(fn, delai)
  local fin = sf.clock() + (delai or 3000)
  while true do
    local r = fn()
    if r then return r end
    if sf.clock() >= fin then return nil end
    sf.sleep(150)
  end
end
local function cliquable(item)
  local courant = item
  for _ = 1, 5 do
    if not courant then return nil end
    if courant.clickable then return courant end
    courant = courant:parent()
  end
  return nil
end

-- ===== Boutons =====
local ACTIONS = {
  {
    cle = 'tout',
    titre = 'Supprimer toutes les notifications',
    requetes = {
      { id = 'dismiss_text' },
      { id = 'notification_dismiss_view' }, -- OnePlus et HyperOS, d'après le script de Silak
      { contentDescription = 'Supprimer toutes les notifications' },
      { contentDescription = 'Clear all notifications' },
      { text = 'Tout effacer' },
      { text = 'Clear all' },
    },
  },
  {
    cle = 'silencieuses',
    titre = 'Effacer toutes les notifications silencieuses',
    requetes = {
      { id = 'btn_clear_all' },
      { contentDescription = 'Effacer toutes les notifications silencieuses' },
      { contentDescription = 'Clear all silent notifications' },
      { textContains = 'notifications silencieuses' },
    },
  },
}

-- Seul un élément cliquable (ou dans un élément cliquable) est un bouton : un simple titre est ignoré.
local function localiser(requetes)
  for _, q in ipairs(requetes) do
    for _, item in ipairs(trouver_tout(q, 10)) do
      local libelle = item.contentDescription or item.text or ''
      -- Un texte long est le contenu d'une notification, pas un bouton.
      if q.id or #libelle <= 60 then
        local c = cliquable(item)
        if c then return c end
      end
    end
  end
  return nil
end

local function volet_affiche()
  return trouver({ id = 'notification_stack_scroller' }) ~= nil or trouver({ id = 'history_button' }) ~= nil
    or trouver({ id = 'notification_dismiss_view' }) ~= nil
end

-- Le menu Actions n'a que 50 millisecondes pour répondre : on regarde l'écran à l'avance.
local disponibles = {}

local function actualiser()
  local nouveaux = {}
  if volet_affiche() then
    for _, a in ipairs(ACTIONS) do
      if localiser(a.requetes) then nouveaux[a.cle] = true end
    end
  end
  disponibles = nouveaux
end

sf.onContentChange(actualiser)
sf.onWindowChange(actualiser)
sf.onAppEnter(actualiser)

local function executer(a)
  local bouton = attendre(function() return localiser(a.requetes) end, 2500)
  if bouton and (essayer(bouton.click, bouton) or essayer(bouton.tap, bouton)) then return end
  dire(a.titre .. ', non disponible')
end

sf.onActions(function()
  local liste = {}
  for _, a in ipairs(ACTIONS) do
    if disponibles[a.cle] then
      liste[#liste + 1] = {
        title = a.titre,
        first = true,
        run = function()
          sf.sleep(300) -- laisse le menu se fermer
          executer(a)
        end,
      }
    end
  end
  if #liste > 0 then return liste end
  return nil
end)

for _, a in ipairs(ACTIONS) do
  sf.onCommand(a.cle, function()
    if not volet_affiche() then dire('Ouvre d’abord le volet de notifications') return end
    executer(a)
  end)
end
