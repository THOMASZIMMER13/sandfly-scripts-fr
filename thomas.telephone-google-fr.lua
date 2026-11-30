-- Téléphone (com.google.android.dialer) pour SandFly : écran épuré et raccourcis.
-- Adaptation du script Talk Forward de Thomas (accueil, clavier, messagerie vocale).

local manifest = {
  id = 'thomas.telephone-google-fr',
  name = 'Téléphone Google : épuré et raccourcis',
  version = '1.0',
  author = 'Thomas Zimmer',
  description = "Masque les sondages et les avatars, raccourcit les annonces et ajoute des raccourcis dans le menu Actions du téléphone Google.",
  minApiVersion = 6,
  testedApiVersion = 6,
  apps = { 'com.google.android.dialer' },
  permissions = { 'screen', 'actions', 'speech', 'input' },
  rules = {
    { match = { text = 'Aidez-nous à progresser' }, hide = true },
    { match = { text = 'Était-ce une entreprise ?' }, hide = true },
    { match = { text = 'Help us improve' }, hide = true },
    { match = { text = 'Was this a business?' }, hide = true },
    { id = 'call_log_entry_avatar', hide = 'all' },
    { id = 'photo', hide = 'all' },
    { match = { contains = 'Contact rapide pour', field = 'contentDescription', inside = { className = 'android.view.View' } }, hide = true },
  },
  commands = {
    { id = 'appeler', title = "Lancer l'appel" },
    { id = 'effacer', title = 'Effacer un chiffre' },
    { id = 'accueil', title = 'Accueil (journal des appels)' },
    { id = 'favoris', title = 'Afficher les favoris' },
    { id = 'contacts', title = 'Afficher les contacts' },
    { id = 'clavier', title = 'Ouvrir le clavier' },
    { id = 'messagerie', title = 'Ouvrir la messagerie vocale' },
    { id = 'rechercher', title = 'Rechercher un contact' },
    { id = 'manques', title = 'Filtrer les appels manqués' },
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
local function cliquable(item)
  local courant = item
  for _ = 1, 5 do
    if not courant then return nil end
    if courant.clickable then return courant end
    courant = courant:parent()
  end
  return nil
end
local function id_court(item) return (item and item.id or ''):match('[^/]*$') end

local function taille_ecran()
  local infos = essayer(sf.device.info)
  if infos and infos.screen and infos.screen.width then
    return infos.screen.width, infos.screen.height
  end
  return 1080, 2400
end

-- ===== Raccourcis =====
-- ids : identifiants fiables ; textes : cherchés seulement hors des lignes du journal.
local RACCOURCIS = {
  { cle = 'appeler', ids = { 'dialpad_voice_call_button' }, textes = { 'Appeler', 'Call' } },
  { cle = 'effacer', ids = { 'deleteButton' }, textes = { 'retour arrière', 'Backspace' } },
  { cle = 'accueil', ids = { 'tab_call_history' }, textes = { 'Accueil', 'Home' } },
  { cle = 'favoris', haut = true, textes = { 'Favoris', 'Favorites' } },
  { cle = 'contacts', haut = true, textes = { 'Afficher les contacts', 'All contacts' } },
  { cle = 'clavier', ids = { 'tab_dialpad' }, textes = { 'Clavier', 'Keypad' } },
  { cle = 'messagerie', ids = { 'tab_voicemail' }, textes = { 'Messagerie vocale', 'Voicemail' } },
  { cle = 'rechercher', ids = { 'search_bar' }, textes = { 'Rechercher dans les contacts', 'Search contacts' } },
  { cle = 'manques', haut = true, textes = { 'Manqués', 'Missed' } },
}
local TITRES, PAR_CLE = {}, {}
for _, c in ipairs(manifest.commands) do TITRES[c.id] = c.title end
for _, r in ipairs(RACCOURCIS) do PAR_CLE[r.cle] = r end

local function dans_une_ligne(item)
  local courant = item
  for _ = 1, 8 do
    if not courant then return false end
    local id = id_court(courant)
    if id:find('call_log_entry_card', 1, true) or id:find('voicemail_entry_row', 1, true) then
      return true
    end
    courant = courant:parent()
  end
  return false
end

local function chercher(r)
  for _, id in ipairs(r.ids or {}) do
    local item = trouver({ id = id })
    if item then return item end
  end
  for _, texte in ipairs(r.textes or {}) do
    for _, q in ipairs({ { text = texte }, { contentDescription = texte } }) do
      for _, item in ipairs(trouver_tout(q, 10)) do
        if not dans_une_ligne(item) then return item end
      end
    end
  end
  return nil
end

-- Vrai si l'élément est dégagé sous la barre de recherche flottante.
local function degage(item)
  local b = item and item.bounds
  if not b or b.bottom <= b.top or b.right <= b.left then return false end
  local barre = trouver({ id = 'search_bar' })
  if barre and barre.bounds and barre.bounds.bottom > barre.bounds.top then
    return b.top >= barre.bounds.bottom
  end
  local _, hauteur = taille_ecran()
  return b.top >= hauteur * 0.125
end

local function remonter()
  local liste = trouver({ id = 'call_log_recycler_view' })
  if liste and essayer(liste.scrollBackward, liste) then return end
  local largeur, hauteur = taille_ecran()
  local x = math.floor(largeur * 0.5)
  essayer(sf.touch.swipe, x, math.floor(hauteur * 0.35), x, math.floor(hauteur * 0.85), 120)
end

local function lancer(cle)
  local r = PAR_CLE[cle]
  local fin = sf.clock() + 6000
  repeat
    local item = chercher(r)
    if item then
      local cible = cliquable(item) or item
      if r.haut and not degage(cible) then
        essayer(cible.focus, cible)
        remonter()
      else
        if cle == 'favoris' then essayer(cible.focus, cible) end
        if essayer(cible.click, cible) or essayer(cible.tap, cible) then return end
      end
    elseif r.haut then
      remonter()
    end
    sf.sleep(250)
  until sf.clock() >= fin
  dire(TITRES[cle] .. ', non disponible')
end

-- ===== État de l'écran =====
-- Le menu Actions n'a que 50 millisecondes pour répondre : on regarde l'écran à l'avance,
-- en deux recherches seulement.
local presents = {}
local MOTIF_IDS = '^(dialpad_voice_call_button|deleteButton|tab_call_history|tab_dialpad|tab_voicemail|search_bar|call_log_recycler_view)$'
local MOTIF_TEXTES = '^(Appeler|Call|retour arrière|Backspace|Accueil|Home|Favoris|Favorites|Afficher les contacts|All contacts|Clavier|Keypad|Messagerie vocale|Voicemail|Rechercher dans les contacts|Search contacts|Manqués|Missed)$'

local function actualiser()
  local ids, textes = {}, {}
  for _, item in ipairs(trouver_tout({ matches = MOTIF_IDS, field = 'id' }, 30)) do
    ids[id_court(item)] = true
  end
  for _, item in ipairs(trouver_tout({ matches = MOTIF_TEXTES }, 40)) do
    if not dans_une_ligne(item) then
      if item.text then textes[item.text] = true end
      if item.contentDescription then textes[item.contentDescription] = true end
    end
  end
  local nouveaux = {}
  for _, r in ipairs(RACCOURCIS) do
    local present = r.haut and ids.call_log_recycler_view
    for _, id in ipairs(r.ids or {}) do present = present or ids[id] end
    for _, t in ipairs(r.textes or {}) do present = present or textes[t] end
    nouveaux[r.cle] = present and true or false
  end
  presents = nouveaux
end

sf.onContentChange(actualiser)
sf.onWindowChange(actualiser)
sf.onAppEnter(actualiser)

-- ===== Menu Actions =====
local function ligne_vocale(item)
  local courant = item
  for _ = 1, 4 do
    if not courant then return nil end
    local id = id_court(courant)
    if id:find('voicemail_entry_row', 1, true) then return courant end
    if id:find('call_log_entry_card', 1, true) then return courant:parent() end
    courant = courant:parent()
  end
  return nil
end

local function attente(fn)
  return function()
    sf.sleep(300) -- laisse le menu se fermer
    fn()
  end
end

sf.onActions(function(item)
  local liste = {}
  if item then
    local ligne = ligne_vocale(item)
    local lecture = ligne and ligne:find({ id = 'play_button' })
    if lecture then
      liste[#liste + 1] = {
        title = 'Lire le message vocal',
        first = true,
        run = attente(function()
          if not essayer(lecture.click, lecture) then dire('Lecture non disponible') end
        end),
      }
    end
  end
  for _, r in ipairs(RACCOURCIS) do
    if presents[r.cle] then
      liste[#liste + 1] = { title = TITRES[r.cle], run = attente(function() lancer(r.cle) end) }
    end
  end
  if #liste > 0 then return liste end
  return nil
end)

-- ===== Annonces =====
sf.onFocus(function(item, texte)
  if not item or not texte then return nil end
  if id_court(item):find('call_button', 1, true) then return 'Appeler' end
  local description = item.contentDescription
  if description and description:find('^Contact rapide pour ') then
    return (texte:gsub('Contact rapide pour ', '', 1))
  end
  return nil
end)

for _, r in ipairs(RACCOURCIS) do
  sf.onCommand(r.cle, function() lancer(r.cle) end)
end
