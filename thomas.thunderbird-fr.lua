-- Thunderbird (net.thunderbird.android) pour SandFly.
-- Adaptation du script Talk Forward de Thomas.
-- Ordre du menu Actions (après Activer) : lu / non lu, étoile (suivi), transférer,
-- répondre à tous, répondre, archiver, supprimer.
-- Dans la liste, Supprimer est placé tout à la fin, après Rédiger et Rechercher.
-- Archiver passe par « Plus d'options » (en haut), « Reclasser… », puis « Archiver ».
-- Depuis la liste, le message est ouvert puis le bouton correspondant est actionné.
-- Après Supprimer ou Archiver depuis la liste, le curseur est placé sur le message suivant.

local manifest = {
  id = 'thomas.thunderbird-fr',
  name = 'Thunderbird : actions rapides',
  version = '1.2',
  author = 'Thomas Zimmer',
  description = "Raccourcis dans le menu Actions de Thunderbird : liste des messages, message ouvert et rédaction.",
  minApiVersion = 6,
  testedApiVersion = 6,
  apps = { 'net.thunderbird.android' },
  permissions = { 'screen', 'actions', 'speech', 'input' },
  rules = {
    { id = 'contact_picture_click_area', hide = 'all' },
    { id = 'star_click_area', hide = 'all' },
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
local function cliquable(item, niveaux)
  local courant = item
  for _ = 1, niveaux or 5 do
    if not courant then return nil end
    if courant.clickable then return courant end
    courant = courant:parent()
  end
  return nil
end
local function cliquer(item)
  if not item then return false end
  local cible = cliquable(item) or item
  if essayer(cible.click, cible) then return true end
  return essayer(cible.tap, cible) == true
end
local function id_court(item) return (item and item.id or ''):match('[^/]*$') end

local largeur_ecran = nil
local function a_l_ecran(item)
  local b = item and item.bounds
  if not b or b.right <= b.left or b.bottom <= b.top then return false end
  if not largeur_ecran then
    local infos = essayer(sf.device.info)
    largeur_ecran = infos and infos.screen and infos.screen.width or nil
  end
  return b.left >= 0 and (not largeur_ecran or b.left < largeur_ecran)
end
-- Les messages voisins restent chargés hors de l'écran : on préfère l'élément visible.
local function bouton(id)
  for _, item in ipairs(trouver_tout({ id = id }, 10)) do
    if a_l_ecran(item) then return item end
  end
  return nil
end

-- ===== Détection de l'écran (par identifiants seulement : le contenu des mails ne compte pas) =====
local MOTIF_ECRAN = '^(send|message_content|message_list|message_scrollview|message_viewpager|delete|toggle_unread|menu_primary_action)$'

local function ecran()
  local ids = {}
  for _, item in ipairs(trouver_tout({ matches = MOTIF_ECRAN, field = 'id' }, 30)) do
    ids[id_court(item)] = item
  end
  if ids.send or ids.message_content then return 'redaction' end
  if ids.message_list then return 'liste' end
  if ids.message_scrollview or ids.message_viewpager or ids.delete or ids.toggle_unread
    or ids.menu_primary_action then
    return 'message'
  end
  return nil
end

-- true : le message est LU (le bouton propose « non lu ») ; nil : inconnu.
local function message_lu(b)
  local d = b and (b.contentDescription or b.text) or ''
  if d == '' then return nil end
  return d:lower():find('non lu', 1, true) ~= nil or d:lower():find('unread', 1, true) ~= nil
end

local etat = { ecran = nil, lu = nil }

local function actualiser()
  etat.ecran = ecran()
  if etat.ecran == 'message' then
    etat.lu = message_lu(bouton('toggle_unread'))
  end
end

sf.onContentChange(actualiser)
sf.onWindowChange(actualiser)
sf.onAppEnter(actualiser)

-- ===== Lignes de la liste : élément cliquable qui contient un « subject » =====
local function ligne_de(item)
  local courant = item
  for _ = 1, 6 do
    if not courant then return nil end
    if courant.clickable and id_court(courant) ~= 'subject' and courant:find({ id = 'subject' }) then
      return courant
    end
    courant = courant:parent()
  end
  return nil
end

local function signature(ligne)
  local objet = ligne:find({ id = 'subject' })
  local date = ligne:find({ id = 'date' })
  return {
    objet = objet and objet.text or '',
    date = date and date.text or '',
    haut = ligne.bounds and ligne.bounds.top or 0,
    non_lu = objet ~= nil and (objet.contentDescription or ''):find('^non lus') ~= nil,
  }
end

local function meme(a, b)
  return a.objet == b.objet and (a.date == '' or a.date == b.date)
end

-- Même message (objet et date, le plus proche en hauteur). Jamais « la première ligne venue ».
local function retrouver(ligne, sig)
  local fraiche = essayer(ligne.refresh, ligne)
  if fraiche and meme(sig, signature(fraiche)) then return fraiche end
  if sig.objet == '' then return nil end
  local meilleure, ecart = nil, nil
  for _, objet in ipairs(trouver_tout({ id = 'subject', text = sig.objet }, 20)) do
    local r = ligne_de(objet)
    if r then
      local s = signature(r)
      if meme(sig, s) then
        local d = math.abs(s.haut - sig.haut)
        if not ecart or d < ecart then meilleure, ecart = r, d end
      end
    end
  end
  return meilleure
end

-- ===== Actions dans un message ouvert =====
local MENU = {
  -- Libellé exact d'abord : « Transférer en tant que fichier joint » existe aussi.
  transferer = { { text = 'Transférer' }, { text = 'Forward' }, { textContains = 'Transf' }, { textContains = 'Forward' } },
  tous = { { text = 'Répondre à tous' }, { text = 'Reply all' } },
  reclasser = { { textContains = 'Reclasser' }, { textContains = 'Refile' } },
  archiver = { { text = 'Archiver' }, { text = 'Archive' } },
}
local PLUS_OPTIONS = { { contentDescription = "Plus d'options" }, { contentDescription = 'Plus d’options' },
  { contentDescription = 'More options' } }

-- Un lien ou un texte du mail ne doit jamais passer pour une entrée de menu.
local function dans_le_mail(item)
  local courant = item
  for _ = 1, 60 do
    if not courant then return false end
    if id_court(courant) == 'message_content' or (courant.className or ''):find('WebView$') then return true end
    courant = courant:parent()
  end
  return false
end

local function entree_menu(requetes)
  for _, q in ipairs(requetes) do
    -- Le bouton de la barre d'outils, quand Thunderbird l'affiche, convient aussi.
    for _, item in ipairs(trouver_tout(q, 10)) do
      local libelle = item.text or item.contentDescription or ''
      local c = cliquable(item, 3)
      if c and #libelle <= 40 and not dans_le_mail(item) then return c end
    end
  end
  return nil
end

-- Archivage : « Plus d'options » en haut de l'écran, « Reclasser… », puis « Archiver ».
local function archiver()
  local plus = attendre(function()
    for _, q in ipairs(PLUS_OPTIONS) do
      for _, item in ipairs(trouver_tout(q, 5)) do
        if a_l_ecran(item) and not dans_le_mail(item) then return item end
      end
    end
    return nil
  end, 3000)
  if not plus or not cliquer(plus) then return false end
  sf.sleep(300)
  local suite = attendre(function()
    local r = entree_menu(MENU.reclasser)
    if r then return { entree = r, reclasser = true } end
    local a = entree_menu(MENU.archiver)
    if a then return { entree = a } end
    return nil
  end, 3000)
  if not suite or not cliquer(suite.entree) then return false end
  if not suite.reclasser then return true end
  sf.sleep(300)
  local entree = attendre(function() return entree_menu(MENU.archiver) end, 3000)
  return entree ~= nil and cliquer(entree)
end

local function dans_le_message(cle, titre)
  local function echec() dire(titre .. ', non disponible') end
  if cle == 'lu' or cle == 'non_lu' then
    local b = attendre(function()
      local x = bouton('toggle_unread')
      if x and message_lu(x) ~= nil then return x end
      return nil
    end, 3000)
    if not b then echec() return end
    local lu = message_lu(b)
    -- Ouvrir un message le marque déjà comme lu : on n'appuie que si l'état diffère.
    if (cle == 'non_lu' and lu) or (cle == 'lu' and not lu) then
      if not cliquer(b) then echec() return end
    end
    etat.lu = cle == 'lu'
    dire(cle == 'lu' and 'Marqué comme lu' or 'Marqué comme non lu')
    return
  end
  local direct = { supprimer = 'delete', repondre = 'menu_primary_action', etoile = 'flagged' }
  if direct[cle] then
    local b = attendre(function() return bouton(direct[cle]) end, 3000)
    if not b or not cliquer(b) then echec() return end
    if cle == 'supprimer' then dire('Supprimé') end
    if cle == 'etoile' then dire('Étoile modifiée') end
    return true
  end
  if cle == 'archiver' then
    if not archiver() then echec() return end
    dire('Archivé')
    return true
  end
  local plus = attendre(function() return bouton('menu_overflow') end, 3000)
  if not plus or not cliquer(plus) then echec() return end
  sf.sleep(300)
  local entree = attendre(function() return entree_menu(MENU[cle]) end, 3000)
  if not entree or not cliquer(entree) then echec() return end
end

-- ===== Retour dans la liste : sans cela, le curseur retombe tout en haut =====

local function lignes_de_la_liste()
  local lignes = {}
  for _, objet in ipairs(trouver_tout({ id = 'subject' }, 30)) do
    local r = ligne_de(objet)
    if r then
      local s = signature(r)
      lignes[#lignes + 1] = { ligne = r, sig = s }
    end
  end
  table.sort(lignes, function(a, b) return a.sig.haut < b.sig.haut end)
  return lignes
end

-- Notés avant d'ouvrir le message : le suivant, le précédent et la place de la ligne.
local function voisins(sig)
  local lignes = lignes_de_la_liste()
  local rang, ecart = nil, nil
  for i, l in ipairs(lignes) do
    if meme(sig, l.sig) then
      local d = math.abs(l.sig.haut - sig.haut)
      if not ecart or d < ecart then rang, ecart = i, d end
    end
  end
  if not rang then return { haut = sig.haut } end
  return {
    haut = sig.haut,
    suivant = lignes[rang + 1] and lignes[rang + 1].sig,
    precedent = lignes[rang - 1] and lignes[rang - 1].sig,
  }
end

local function choisir(lignes, supprime, v)
  local function chercher(sig)
    if not sig then return nil end
    for _, l in ipairs(lignes) do
      if meme(sig, l.sig) then return l end
    end
    return nil
  end
  local trouve = chercher(v.suivant)
  if trouve then return trouve end
  -- La ligne supprimée était la dernière visible : on prend celle qui a pris sa place.
  for _, l in ipairs(lignes) do
    if l.sig.haut >= v.haut and not meme(supprime, l.sig) then return l end
  end
  return chercher(v.precedent) or lignes[#lignes]
end

local function sur_la_ligne(sig)
  local item = essayer(sf.screen.focused)
  local r = item and ligne_de(item)
  return r ~= nil and meme(sig, signature(r))
end

local function revenir_sur_le_suivant(supprime, v)
  -- Si Thunderbird affiche un autre message au lieu de la liste, on ne touche à rien.
  if not attendre(function() return ecran() == 'liste' end, 5000) then return end
  sf.sleep(500)
  -- La ligne supprimée peut rester un instant affichée pendant l'animation.
  attendre(function()
    for _, l in ipairs(lignes_de_la_liste()) do
      if meme(supprime, l.sig) then return nil end
    end
    return true
  end, 1500)
  local cible = attendre(function() return choisir(lignes_de_la_liste(), supprime, v) end, 2000)
  if not cible then return end
  -- SandFly replace parfois le curseur après coup : on vérifie et on recommence.
  for _ = 1, 3 do
    local ligne = essayer(cible.ligne.refresh, cible.ligne)
    if not ligne or not meme(cible.sig, signature(ligne)) then
      ligne = retrouver(cible.ligne, cible.sig)
    end
    if not ligne then return end
    cible.ligne = ligne
    if not sur_la_ligne(cible.sig) then essayer(ligne.focus, ligne) end
    sf.sleep(700)
    if ecran() ~= 'liste' or sur_la_ligne(cible.sig) then return end
  end
end

local function depuis_la_liste(ligne, sig, cle, titre)
  local r = retrouver(ligne, sig)
  if not r then dire(titre .. ', non disponible') return end
  local retire = cle == 'supprimer' or cle == 'archiver'
  local v = retire and voisins(signature(r)) or nil
  if not cliquer(r) then dire(titre .. ', non disponible') return end
  local ouvert = attendre(function() return ecran() == 'message' end, 6000)
  if not ouvert then dire(titre .. ', non disponible') return end
  sf.sleep(300)
  if dans_le_message(cle, titre) and retire then revenir_sur_le_suivant(sig, v) end
end

-- ===== Menu Actions =====
local function ajouter(liste, titre, fn, premiere)
  liste[#liste + 1] = {
    title = titre,
    first = premiere ~= false,
    run = function()
      sf.sleep(300) -- laisse le menu se fermer
      fn(titre)
    end,
  }
end

sf.onActions(function(item)
  local liste = {}
  if etat.ecran == 'redaction' then
    ajouter(liste, 'Envoyer le message', function(t)
      local b = trouver({ id = 'send' })
      if b and cliquer(b) then dire('Envoi du message') else dire(t .. ', non disponible') end
    end)
    ajouter(liste, 'Ajouter un fichier joint', function(t)
      local b = trouver({ id = 'add_attachment' })
      if not b or not cliquer(b) then dire(t .. ', non disponible') end
    end)
    return liste
  end

  local ligne, supprimer = nil, nil
  if etat.ecran ~= 'message' and item then ligne = ligne_de(item) end
  if ligne or etat.ecran == 'message' then
    local sig = ligne and signature(ligne)
    local non_lu = false
    if ligne then non_lu = sig.non_lu else non_lu = etat.lu == false end
    local function action(titre, cle, premiere)
      ajouter(liste, titre, function(t)
        if ligne then depuis_la_liste(ligne, sig, cle, t) else dans_le_message(cle, t) end
      end, premiere)
    end
    supprimer = function(premiere) action('Supprimer', 'supprimer', premiere) end
    if non_lu then action('Marquer comme lu', 'lu') else action('Marquer comme non lu', 'non_lu') end
    action("Ajouter ou retirer l'étoile", 'etoile')
    action('Transférer', 'transferer')
    action('Répondre à tous', 'tous')
    action('Répondre', 'repondre')
    action('Archiver', 'archiver')
    -- Dans la liste, Supprimer est ajouté tout à la fin, plus bas.
    if not ligne then supprimer() end
  end

  if etat.ecran == 'liste' then
    ajouter(liste, 'Rédiger un message', function(t)
      local b = trouver({ id = 'floating_action_button' })
      if not b or not cliquer(b) then dire(t .. ', non disponible') end
    end, false)
    ajouter(liste, 'Rechercher', function(t)
      local b = trouver({ id = 'search_button' })
      if not b or not cliquer(b) then dire(t .. ', non disponible') end
    end, false)
  end
  if ligne then supprimer(false) end
  if #liste > 0 then return liste end
  return nil
end)
