-- AquaMail (org.kman.AquaMail) pour SandFly.
-- Adaptation du script Talk Forward de Thomas, enrichie avec des idées du script
-- "AquaMail (MHS)" de MHS Softwares (sélection, dossier, lecture courte, message ouvert).
--
-- Dans la liste, menu Actions d'un message, dans cet ordre (après Activer) :
--   marquer lu / non lu, suivi, transférer, répondre à tous, répondre, archiver, supprimer,
--   puis sélectionner et déplacer vers un dossier.
-- Dans un message ouvert : suivi, transférer, répondre à tous, répondre, supprimer,
--   puis dire l'expéditeur, répondre (nouveau message), traduire, pièces jointes.

local manifest = {
  id = 'thomas.aquamail-fr',
  name = 'AquaMail (français)',
  version = '1.1',
  author = 'Thomas Zimmer (idées ajoutées : MHS Softwares)',
  description = "Raccourcis dans le menu Actions d'AquaMail (liste et message ouvert), publicités et éléments inutiles masqués.",
  minApiVersion = 6,
  testedApiVersion = 6,
  apps = { 'org.kman.AquaMail' },
  permissions = { 'screen', 'actions', 'speech', 'input' },
  settings = {
    { key = 'lectureCourte', type = 'switch', title = "Lecture courte des messages : état, expéditeur, objet et date", default = false },
    { key = 'controleActions', type = 'switch', title = "Choisir la commande de lecture Actions à l'ouverture d'un message", default = false },
  },
  rules = {
    { id = 'mys-wrapper', hide = 'all' },
    { id = 'abgcp', hide = 'all' },
    { match = { className = 'WebView', has = { id = 'mys-wrapper' } }, hide = 'all' },
    { id = 'message_display_remove_ads', hide = 'all' },
    { match = { textContains = 'Indicateur de suivi', parentId = 'message_item_root' }, hide = true },
    { match = { textContains = 'Sélecteur', parentId = 'message_item_root' }, hide = true },
  },
  commands = {
    { id = 'infos', title = "Dire l'expéditeur, l'objet et la date du message ouvert" },
    { id = 'ligne', title = 'Lire en entier le message sélectionné dans la liste' },
    { id = 'repondre', title = 'Répondre au message ouvert' },
    { id = 'repondre_tous', title = 'Répondre à tous au message ouvert' },
    { id = 'transferer', title = 'Transférer le message ouvert' },
    { id = 'supprimer', title = 'Mettre le message ouvert à la corbeille' },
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
  return b.left >= 0 and (not largeur_ecran or b.right <= largeur_ecran + 1)
end
-- Les messages voisins restent chargés hors de l'écran : on ne garde que l'élément visible.
local function trouver_visible(q)
  for _, item in ipairs(trouver_tout(q, 20)) do
    if a_l_ecran(item) then return item end
  end
  return nil
end

-- ===== Lignes de la liste =====
local LIGNE = 'message_item_root'
local PREFIXES = {
  { 'Sélectionné, ', 'selectionne' },
  { 'Non lu, ', 'non_lu' },
  { 'Suivi, ', 'suivi' },
}

local function analyser(texte)
  local info = { selectionne = false, non_lu = false, suivi = false }
  local t = texte or ''
  local change = true
  while change do
    change = false
    for _, p in ipairs(PREFIXES) do
      if t:sub(1, #p[1]) == p[1] then
        info[p[2]] = true
        t = t:sub(#p[1] + 1)
        change = true
      end
    end
    local reste = t:match('^Conversation, %d+ messages?, (.*)$')
      or t:match('^Conversation développée, (.*)$')
      or t:match('^Message fils %d+ de %d+, (.*)$')
    if reste then t = reste; change = true end
  end
  -- La signature identifie le message, quel que soit son état.
  info.signature = t:sub(1, 90)
  return info
end

local function ligne_de(item)
  local courant = item
  for _ = 1, 6 do
    if not courant then return nil end
    if id_court(courant) == LIGNE then return courant end
    courant = courant:parent()
  end
  return nil
end

-- Retrouve le même message (jamais "la première ligne") ; sinon nil et la raison.
local function retrouver(ligne, signature)
  local fraiche = essayer(ligne.refresh, ligne)
  if fraiche and id_court(fraiche) == LIGNE and analyser(fraiche.text).signature == signature then
    return fraiche
  end
  local trouvee, nombre = nil, 0
  for _, r in ipairs(trouver_tout({ id = LIGNE }, 50)) do
    if analyser(r.text).signature == signature then
      nombre = nombre + 1
      trouvee = trouvee or r
    end
  end
  if nombre == 1 then return trouvee end
  if nombre > 1 then return nil, 'Plusieurs messages identiques, action annulée' end
  return nil, 'Message introuvable, action annulée'
end

-- La barre de sélection reste présente (hauteur 0) quand rien n'est sélectionné.
local function barre_selection()
  local compteur = trouver({ id = 'message_list_side_action_text' })
  if not compteur then return nil end
  local barre = compteur:parent()
  if not barre then return nil end
  local b = barre.bounds
  local active = b ~= nil and b.bottom > b.top
  if not active then
    for _, r in ipairs(trouver_tout({ id = LIGNE }, 50)) do
      if analyser(r.text).selectionne then active = true break end
    end
  end
  if not active then return nil end
  return barre, tonumber(compteur.text or '') or 1
end

-- ===== État de l'écran =====
-- Le menu Actions n'a que 50 millisecondes pour répondre : on regarde l'écran à l'avance.
local etat = { selection = false, nombre = 0, message = false, suivi = nil, pieces = false }
local en_cours = false

local function choisir_controle_actions()
  if not essayer(sf.settings.get, 'controleActions') then return end
  for _, c in ipairs(essayer(sf.commands.list) or {}) do
    local id = tostring(c.id)
    if id:find('^SET_READING_CONTROL:') and id:lower():find('actions', 1, true) then
      essayer(sf.commands.run, id)
      return
    end
  end
end

local function lire_etat()
  local position = trouver_visible({ id = 'message_position_info' })
  local message = position ~= nil
  etat.message = message
  if message then
    etat.selection, etat.nombre = false, 0
    local etoile = trouver_visible({ id = 'message_star' })
    if etoile then etat.suivi = etoile.checked == true else etat.suivi = nil end
    etat.pieces = trouver_visible({ id = 'message_show_attachments' }) ~= nil
  else
    local barre, nombre = barre_selection()
    etat.selection = barre ~= nil
    etat.nombre = nombre or 0
  end
end

local function actualiser()
  if en_cours then return end
  en_cours = true
  local avant = etat.message
  local ok, erreur = pcall(lire_etat)
  en_cours = false
  if not ok then sf.log.debug('état : ' .. tostring(erreur)) return end
  if etat.message and not avant then
    sf.sleep(350)
    choisir_controle_actions()
  end
end

sf.onContentChange(actualiser)
sf.onWindowChange(actualiser)
sf.onAppEnter(actualiser)

-- ===== Actions de la liste =====
local BOUTONS = {
  corbeille = { { contentDescription = 'Mettre à la corbeille' } },
  lu = { { contentDescription = 'Marquer lu' }, { contentDescription = 'Marquer comme lu' } },
  non_lu = { { contentDescription = 'Marquer non lu' }, { contentDescription = 'Marquer comme non lu' } },
  suivi = { { textContains = 'suivi' } },
  dossier = { { textContains = 'Déplacer vers le dossier' } },
  plus = { { contentDescription = "Plus d'options" } },
}

local function bouton_de(barre, cle)
  for _, q in ipairs(BOUTONS[cle]) do
    local b = barre:find(q)
    if b then return b end
  end
  return nil
end

-- Sélectionne le message si besoin, puis appuie sur un bouton de la barre de sélection.
-- options : bouton, fait (phrase), menu (entrée de "Plus d'options"), contraire.
local function action_barre(ligne, signature, options)
  local r, raison = retrouver(ligne, signature)
  if not r then dire(raison) return end
  local deja_selectionne = analyser(r.text).selectionne
  if not deja_selectionne then
    if barre_selection() then
      dire('Une sélection est en cours, action annulée')
      return
    end
    if not essayer(r.longClick, r) then
      dire('Impossible de sélectionner le message')
      return
    end
  end
  local barre = attendre(function()
    local b, nombre = barre_selection()
    if b then return { barre = b, nombre = nombre } end
    return nil
  end, 3000)
  if not barre then dire('Action non disponible') return end
  if not deja_selectionne and barre.nombre > 1 then
    dire('Plusieurs messages sont sélectionnés, action annulée')
    return
  end
  local bouton = attendre(function()
    local b = barre_selection()
    if not b then return nil end
    local cible = bouton_de(b, options.menu and 'plus' or options.bouton)
    if cible then return { cible = cible } end
    if options.contraire and bouton_de(b, options.contraire) then return { deja = true } end
    return nil
  end, 2500)
  if not bouton then dire('Action non disponible') return end
  if bouton.deja then dire('Déjà dans cet état') return end
  if not cliquer(bouton.cible) then dire('Action non disponible') return end
  if options.menu then
    local entree = attendre(function()
      return trouver({ id = 'bb_menu_item_title', text = options.menu })
    end, 3000)
    if not entree or not cliquer(entree) then dire('Action non disponible') return end
  end
  if options.fait then dire(options.fait) end
end

local function basculer_selection(ligne, signature)
  local r, raison = retrouver(ligne, signature)
  if not r then dire(raison) return end
  local avant = analyser(r.text).selectionne
  local case = r:find({ textContains = 'Sélecteur' })
  local ok = case and essayer(case.click, case)
  if not ok and not avant then ok = essayer(r.longClick, r) end
  if not ok then dire('Impossible de modifier la sélection') return end
  dire(avant and 'Désélectionné' or 'Sélectionné')
  sf.sleep(500)
  local apres = retrouver(r, signature)
  if apres then essayer(apres.focus, apres) end
end

-- Appuie sur une entrée du panneau d'actions d'un message ouvert.
local function entree_panneau(libelle)
  local entree = attendre(function()
    return trouver_visible({ id = 'bottomSheetItemText', text = libelle })
  end, 2000)
  if entree then return entree end
  -- Entrée plus bas dans le panneau : on le développe.
  local panneau = trouver_visible({ id = 'bottom_sheet_menu' })
  if panneau then
    essayer(panneau.expand, panneau)
    sf.sleep(600)
  end
  return trouver_visible({ id = 'bottomSheetItemText', text = libelle })
    or trouver({ id = 'bottomSheetItemText', text = libelle })
end

local function appuyer_panneau(libelle, fait)
  local entree = entree_panneau(libelle)
  if not entree or not cliquer(entree) then
    dire('Action non disponible')
    return
  end
  if fait then dire(fait) end
end

local function ouvrir_puis(ligne, signature, libelle)
  local r, raison = retrouver(ligne, signature)
  if not r then dire(raison) return end
  if not essayer(r.click, r) then dire('Impossible d’ouvrir le message') return end
  local ouvert = attendre(function()
    return trouver_visible({ id = 'message_position_info' }) or trouver_visible({ id = 'bottom_sheet_menu' })
  end, 5000)
  if not ouvert then dire('Le message ne s’est pas ouvert') return end
  appuyer_panneau(libelle)
end

-- ===== Actions du message ouvert =====
local function dire_infos()
  local parties = {}
  for _, id in ipairs({ 'message_from_short', 'message_subject_short', 'message_when_short', 'message_position_info' }) do
    local e = trouver_visible({ id = id })
    local t = e and (e.text or e.contentDescription) or ''
    if t ~= '' then parties[#parties + 1] = t end
  end
  if #parties == 0 then dire("Ouvre d'abord un message") return end
  dire(table.concat(parties, ', '))
end

local function basculer_etoile()
  local etoile = trouver_visible({ id = 'message_star' })
  if not etoile then dire('Action non disponible') return end
  local avant = etoile.checked == true
  if not cliquer(etoile) then dire('Action non disponible') return end
  etat.suivi = not avant
  dire(avant and 'Suivi retiré' or 'Message suivi')
end

local function pieces_jointes()
  local e = trouver_visible({ id = 'message_show_attachments' })
  if not e or not cliquer(e) then dire('Aucune pièce jointe trouvée') end
end

-- ===== Menu Actions =====
-- dernier : placée après les actions de l'application, donc tout à la fin du menu
-- (premier balayage vers le haut dans la commande de lecture Actions).
local function ajouter(liste, titre, fn, dernier)
  liste[#liste + 1] = {
    title = titre,
    first = not dernier,
    run = function()
      sf.sleep(300) -- laisse le menu se fermer
      fn()
    end,
  }
end

sf.onActions(function(item)
  if not item then return nil end
  local liste = {}
  local ligne = ligne_de(item)
  if ligne then
    local info = analyser(ligne.text)
    local sig = info.signature
    local selection = info.selectionne or etat.selection
    if selection and not info.selectionne then
      ajouter(liste, 'Sélectionner', function() basculer_selection(ligne, sig) end)
      return liste
    end
    local plusieurs = selection and etat.nombre > 1
    local function titre(simple, groupe) return plusieurs and groupe or simple end
    local function barre(t, options, dernier)
      ajouter(liste, t, function() action_barre(ligne, sig, options) end, dernier)
    end
    if info.non_lu then
      barre(titre('Marquer lu', 'Marquer la sélection comme lue'),
        { bouton = 'lu', contraire = 'non_lu', fait = 'Marqué comme lu' })
    else
      barre(titre('Marquer non lu', 'Marquer la sélection comme non lue'),
        { bouton = 'non_lu', contraire = 'lu', fait = 'Marqué comme non lu' })
    end
    barre(titre(info.suivi and 'Retirer le suivi' or 'Marquer suivi', 'Suivi de la sélection'),
      { bouton = 'suivi', fait = 'Suivi modifié' })
    if not selection then
      ajouter(liste, 'Transférer', function() ouvrir_puis(ligne, sig, 'Transférer') end)
      ajouter(liste, 'Répondre à tous', function() ouvrir_puis(ligne, sig, 'Répondre à tous') end)
      ajouter(liste, 'Répondre', function() ouvrir_puis(ligne, sig, 'Répondre') end)
    end
    ajouter(liste, selection and 'Désélectionner' or 'Sélectionner',
      function() basculer_selection(ligne, sig) end)
    barre(titre('Déplacer vers un dossier', 'Déplacer la sélection vers un dossier'),
      { bouton = 'dossier' })
    barre(titre('Archiver', 'Archiver la sélection'),
      { menu = 'Archiver', fait = 'Archivé' })
    -- Toujours en dernier.
    barre(titre('Supprimer', 'Supprimer la sélection'),
      { bouton = 'corbeille', fait = 'Mis à la corbeille' }, true)
    return liste
  end
  if etat.message then
    local suivi = 'Suivi'
    if etat.suivi == true then suivi = 'Retirer le suivi' elseif etat.suivi == false then suivi = 'Marquer suivi' end
    ajouter(liste, suivi, basculer_etoile)
    ajouter(liste, 'Transférer', function() appuyer_panneau('Transférer') end)
    ajouter(liste, 'Répondre à tous', function() appuyer_panneau('Répondre à tous') end)
    ajouter(liste, 'Répondre', function() appuyer_panneau('Répondre') end)
    ajouter(liste, "Dire l'expéditeur et l'objet", dire_infos)
    ajouter(liste, 'Répondre par un nouveau message', function() appuyer_panneau('Répondre nouveau') end)
    ajouter(liste, 'Traduire', function() appuyer_panneau('Traduire') end)
    if etat.pieces then ajouter(liste, 'Voir les pièces jointes', pieces_jointes) end
    -- Toujours en dernier.
    ajouter(liste, 'Supprimer', function() appuyer_panneau('Mettre à la corbeille', 'Mis à la corbeille') end, true)
    return liste
  end
  return nil
end)

-- ===== Lecture courte (réglage) =====
local MOIS = { 'janv', 'févr', 'mars', 'avr', 'mai', 'juin', 'juil', 'août', 'sept', 'oct', 'nov', 'déc' }
local JOURS = { ['lun'] = true, ['mar'] = true, ['mer'] = true, ['jeu'] = true, ['ven'] = true, ['sam'] = true, ['dim'] = true, ['hier'] = true }

local function est_date(mot)
  if mot:find('^%d%d?:%d%d$') or mot:find('^%d%d?/%d%d?/%d%d%d?%d?$') then return true end
  local sans_point = mot:lower():gsub('%.$', '')
  if JOURS[sans_point] then return true end
  local suite = mot:match('^%d%d? (.+)$') or mot:match('^1er (.+)$')
  if suite and #suite <= 14 then
    for _, m in ipairs(MOIS) do
      if suite:sub(1, #m) == m then return true end
    end
  end
  return false
end

local function est_etat(mot)
  return mot == 'Sélectionné' or mot == 'Non lu' or mot == 'Suivi' or mot == 'Conversation'
    or mot == 'Conversation développée' or mot:find('^%d+ messages?$') ~= nil
    or mot:find('^Message fils %d+ de %d+$') ~= nil
end

local function raccourcir(texte)
  local mots = {}
  for m in (texte .. ', '):gmatch('(.-), ') do mots[#mots + 1] = m end
  local premier = 1
  while premier <= #mots and est_etat(mots[premier]) do premier = premier + 1 end
  local quand
  for i = premier + 2, #mots do
    if est_date(mots[i]) then quand = i break end
  end
  if not quand then return nil end
  local parties = {}
  for i = 1, premier - 1 do parties[#parties + 1] = mots[i] end
  parties[#parties + 1] = mots[quand - 1]
  parties[#parties + 1] = table.concat(mots, ', ', premier, quand - 2)
  parties[#parties + 1] = mots[quand]
  for i = quand + 1, #mots do
    if mots[i]:find('^Avec pièces? jointes?') then
      parties[#parties + 1] = 'avec pièce jointe'
      break
    end
  end
  return table.concat(parties, ', ')
end

sf.onFocus(function(item)
  if not item or id_court(item) ~= LIGNE or not item.text then return nil end
  if not sf.settings.get('lectureCourte') then return nil end
  return raccourcir(item.text)
end)

-- ===== Commandes (à attribuer dans Réglages > Commandes > Scripts) =====
sf.onCommand('infos', dire_infos)

sf.onCommand('ligne', function(event)
  local ligne = ligne_de(event.node or essayer(sf.screen.focused))
  if not ligne or not ligne.text then dire('Place-toi d’abord sur un message de la liste') return end
  dire(ligne.text)
end)

local function commande_panneau(id, libelle, fait)
  sf.onCommand(id, function()
    if not trouver_visible({ id = 'message_position_info' }) then
      dire("Ouvre d'abord un message")
      return
    end
    appuyer_panneau(libelle, fait)
  end)
end
commande_panneau('repondre', 'Répondre')
commande_panneau('repondre_tous', 'Répondre à tous')
commande_panneau('transferer', 'Transférer')
commande_panneau('supprimer', 'Mettre à la corbeille', 'Mis à la corbeille')
