-- FairEmail (eu.faircode.email) pour SandFly.
-- S'appuie sur les actions d'accessibilité que FairEmail pose sur chaque message :
-- le message n'a plus besoin d'être ouvert pour agir dessus.
-- Refuse d'agir si le message visé ne peut pas être identifié avec certitude.
-- Ne valide jamais une fenêtre de confirmation à ta place.

local manifest = {
  id = 'thomas.fairemail-fr',
  name = 'FairEmail : actions',
  version = '1.5',
  author = 'Thomas Zimmer',
  description = "Dans FairEmail : supprimer en dernière action, lu ou non lu en tête dans un message ouvert, envoyer, annuler la suppression, annonces raccourcies et boutons renommés, liste des dossiers en un seul arrêt par dossier, et dans le texte d'un mail, balayage droite ou gauche = paragraphe suivant ou précédent.",
  minApiVersion = 6,
  testedApiVersion = 6,
  apps = { 'eu.faircode.email' },
  permissions = { 'screen', 'actions', 'speech', 'input' },
  commands = {
    { id = 'para_suivant', title = 'Paragraphe suivant dans le mail', gesture = 'swipeRight' },
    { id = 'para_precedent', title = 'Paragraphe précédent dans le mail', gesture = 'swipeLeft' },
  },
  rules = {
    -- FairEmail donne à ces boutons un nom faux, ou aucun nom.
    { match = { id = 'button', contentDescription = 'Modifier la taille du texte' },
      activity = 'ActivityCompose', label = 'Chiffrer' },
    { match = { id = 'ibMore', className = 'ImageButton' },
      activity = 'ActivityCompose', label = "Afficher les autres options d'envoi" },
    -- Liste des dossiers : un seul arrêt par dossier. Le nombre de messages et le bouton
    -- « Non lu » sont sautés, Déplier ou Replier passe dans le menu Actions.
    { match = { id = 'tvMessages', inside = { id = 'rvFolder' } }, hide = true },
    { match = { id = 'ibMessages', inside = { id = 'rvFolder' } }, hide = true },
    { match = { id = 'ibExpander', inside = { id = 'rvFolder' } }, hide = true },
  },
}

-- ===== Outils =====
local function essayer(f, ...)
  local ok, r = pcall(f, ...)
  if ok then return r end
  sf.log.debug('erreur : ' .. tostring(r))
  return nil
end
local function trouver(q) return essayer(sf.screen.find, q) end
local function dire(t) essayer(sf.speak, t, { interrupt = true }) end
local function id_court(item) return (item and item.id or ''):match('[^/]*$') end

-- ===== Actions posées par FairEmail sur un message =====
local LU = { 'Marquer comme lu', 'Marquer comme non lu', 'Mark read', 'Mark unread' }
local DEPLIER = { 'Déplier', 'Replier', 'Expand', 'Collapse' }
local REPONDRE = { 'Répondre', 'Reply' }
local PLUS = { "Plus d'options", 'More options' }
local SUPPRIMER = { 'Supprimer', 'Trash' }
local SUPPRIMER_SELECTION = { 'Supprimer la sélection', 'Trash selection' }

-- Nom de la première action de la ligne qui figure dans la liste donnée.
local function action_de(ligne, noms)
  for _, a in ipairs(ligne.actions or {}) do
    for _, nom in ipairs(noms) do
      if a.label == nom then return nom end
    end
  end
  return nil
end

-- Le message qui porte l'élément : lui-même ou l'un de ceux qui l'entourent.
-- Les dossiers et les pièces jointes ont le même identifiant, mais pas ces actions.
local function ligne_de(item)
  local courant = item
  for _ = 1, 8 do
    if not courant then return nil end
    if id_court(courant) == 'clItem' and action_de(courant, LU) then return courant end
    courant = courant:parent()
  end
  return nil
end

-- La liste a pu bouger depuis l'ouverture du menu : on ne garde que le même message.
local function retrouver(ligne, description)
  local fraiche = essayer(ligne.refresh, ligne)
  if fraiche and fraiche.contentDescription == description then return fraiche end
  if not description or description == '' then return nil end
  local trouvees = essayer(sf.screen.findAll, { id = 'clItem', contentDescription = description }, 2)
  if trouvees and #trouvees == 1 then return trouvees[1] end
  return nil
end

local function executer(ligne, description, nom)
  local fraiche = retrouver(ligne, description)
  if not fraiche then dire('Message non identifié, action annulée') return end
  if not action_de(fraiche, { nom }) then dire(nom .. ', non disponible') return end
  if not essayer(fraiche.perform, fraiche, nom) then dire(nom .. ', échec') end
end

-- ===== Liste des dossiers =====
-- La ligne d'un dossier : un élément clItem placé dans la liste rvFolder.
local function est_ligne_dossier(item)
  if not item or id_court(item) ~= 'clItem' then return false end
  local courant = item:parent()
  for _ = 1, 3 do
    if not courant then return false end
    if id_court(courant) == 'rvFolder' then return true end
    courant = courant:parent()
  end
  return false
end

local function champ_de(ligne, id)
  return essayer(ligne.find, ligne, { id = id })
end

-- « Deleted (5) » devient « Deleted, 5 non lus ». Entre les parenthèses, FairEmail ajoute
-- ▾ quand le compte inclut des sous-dossiers repliés, et ⭑ pour d'autres messages.
local function annonce_dossier(ligne)
  local champ = champ_de(ligne, 'tvName')
  local texte = champ and champ.text
  if not texte or texte == '' then return nil end
  local nom, compte = texte:match('^(.+) %(([^()]*)%)$')
  if not nom then return texte end
  local chiffres = compte:gsub('▾', ''):gsub('⭑', '')
    :gsub('\u{202F}', ''):gsub('\u{00A0}', ''):gsub('[ ,%.]', '')
  -- Des parenthèses qui font partie du nom du dossier : on ne touche à rien.
  if not chiffres:find('^%d*$') then return texte end
  if chiffres == '' then
    if compte:find('⭑', 1, true) then return nom end
    return texte
  end
  local non_lus = tonumber(chiffres)
  -- Sans sous-dossiers comptés, il ne peut pas y avoir plus de non lus que de messages :
  -- le nombre fait alors partie du nom, comme dans « Factures (2024) ».
  if not compte:find('▾', 1, true) then
    local messages = champ_de(ligne, 'tvMessages')
    local total = messages and messages.text and messages.text:match('[^/]*$')
    total = total and tonumber((total:gsub('%D', '')))
    if total and non_lus > total then return texte end
  end
  return nom .. ', ' .. non_lus .. (non_lus > 1 and ' non lus' or ' non lu')
end

-- Appuie sur le bouton masqué qui déplie ou replie les sous-dossiers.
local function basculer(ligne, nom, titre)
  local fraiche = essayer(ligne.refresh, ligne)
  local champ = fraiche and champ_de(fraiche, 'tvName')
  if not champ or champ.text ~= nom then dire('Dossier non identifié, action annulée') return end
  local bouton = champ_de(fraiche, 'ibExpander')
  if not bouton or not essayer(bouton.click, bouton) then dire(titre .. ', échec') return end
  dire((titre == 'Déplier' or titre == 'Expand') and 'Déplié' or 'Replié')
end

-- ===== Envoi et annulation =====
-- Appuie seulement sur Envoyer : la fenêtre d'envoi reste à valider par toi.
local function envoyer()
  local bouton = trouver({ id = 'action_send' }) or trouver({ id = 'menu_send' })
  if not bouton then dire('Bouton Envoyer introuvable') return end
  if not essayer(bouton.click, bouton) then dire('Envoyer, échec') end
end

local function annuler()
  local bouton = trouver({ id = 'snackbar_action' })
  if bouton and essayer(bouton.click, bouton) then
    dire('Suppression annulée')
  else
    dire("Il n'est plus possible d'annuler")
  end
end

-- ===== État de l'écran =====
-- Le menu Actions n'a que 50 millisecondes pour répondre : on regarde l'écran à l'avance.
local etat = { redaction = false, conversation = false, annuler = false }

-- Tout est cherché en un seul parcours de l'écran : pendant un parcours, SandFly fait
-- attendre les balayages.
local REPERES = {
  matches = '^(etBody|action_send|fabReply|action_delete|snackbar_action)$', field = 'id',
}

local function actualiser()
  local trouves = essayer(sf.screen.findAll, REPERES, 20)
  if not trouves then return end
  local vu = {}
  for _, item in ipairs(trouves) do vu[id_court(item)] = true end
  etat.redaction = (vu.etBody or vu.action_send) == true
  etat.conversation = not etat.redaction and (vu.fabReply or vu.action_delete) == true
  etat.annuler = vu.snackbar_action == true
end

sf.onContentChange(actualiser)
sf.onWindowChange(actualiser)
sf.onAppEnter(actualiser)

-- ===== Se promener dans le texte d'un mail =====
-- Le corps d'un mail est un seul bloc de texte (tvBody). Quand le focus y est, un balayage
-- vers la droite ou la gauche passe au paragraphe suivant ou précédent. Au bout du texte,
-- ou partout ailleurs, le balayage fait ce qu'il fait d'habitude.
local function corps(ev)
  local n = ev and ev.node
  if n and id_court(n) == 'tvBody' then return n end
  return nil
end

local function aller(ev, sens, commande)
  local n = corps(ev)
  if not n then return false end -- avant toute attente : SandFly fait son geste normal
  local ok = essayer(function() return n:moveCursor('paragraph', sens) end)
  if ok ~= true then
    -- plus de paragraphe : on passe à l'élément suivant ou précédent
    essayer(sf.commands.run, commande)
  end
end

sf.onCommand('para_suivant', function(ev) return aller(ev, 'next', 'NEXT') end)
sf.onCommand('para_precedent', function(ev) return aller(ev, 'previous', 'PREVIOUS') end)


-- ===== Menu Actions =====
-- Les actions « en tête » passent avant celles de FairEmail, les autres après.
-- La dernière du menu correspond au premier balayage vers le haut.
sf.onActions(function(item)
  local liste = {}
  local function ajouter(titre, en_tete, fn)
    liste[#liste + 1] = {
      title = titre,
      first = en_tete,
      run = function()
        sf.sleep(300) -- laisse le menu se fermer
        fn()
      end,
    }
  end

  if etat.redaction then
    ajouter('Envoyer le message', true, envoyer)
    return liste
  end

  if est_ligne_dossier(item) then
    local bouton = champ_de(item, 'ibExpander')
    local champ = champ_de(item, 'tvName')
    if bouton and champ then
      local nom = champ.text
      local titre = bouton.contentDescription or 'Déplier ou replier'
      ajouter(titre, true, function() basculer(item, nom, titre) end)
    end
  end

  local ligne = item and ligne_de(item)
  local description = ligne and ligne.contentDescription
  local function sur_message(nom, en_tete)
    if nom then
      ajouter(nom, en_tete, function() executer(ligne, description, nom) end)
    end
  end

  if ligne then
    -- Sur un bouton ou le texte d'un message ouvert, FairEmail ne propose rien.
    local interieur = item ~= ligne
    local ouvert = etat.conversation or action_de(ligne, DEPLIER) ~= nil
    -- Dans la liste, « Marquer comme lu » de FairEmail est déjà en première place.
    if ouvert or interieur then sur_message(action_de(ligne, LU), true) end
    if interieur then
      sur_message(action_de(ligne, REPONDRE), true)
      sur_message(action_de(ligne, PLUS), true)
    end
  end

  if etat.annuler then ajouter('Annuler la suppression', false, annuler) end

  -- Toujours en dernier.
  if ligne then
    sur_message(action_de(ligne, SUPPRIMER_SELECTION) or action_de(ligne, SUPPRIMER), false)
  end

  if #liste > 0 then return liste end
  return nil
end)

-- ===== Annonces =====
-- Un message lu ne dit plus « Lu » ; « Non lu » reste annoncé.
sf.onFocus(function(item, texte)
  if not item or not texte then return end
  if est_ligne_dossier(item) then
    return annonce_dossier(item)
  elseif id_court(item) == 'clItem' then
    local d = item.contentDescription or ''
    if d:find('^Lu, ') or d:find('^Sélectionné, Lu, ') then
      local debut, fin = texte:find('Lu, ', 1, true)
      if debut then return texte:sub(1, debut - 1) .. texte:sub(fin + 1) end
    end
  elseif etat.redaction and not item.id
    and (item.contentDescription or '') == '' and (item.text or '') == ''
    and (item.className or ''):find('ImageButton$')
    and item.bounds and item.bounds.top < 400 then
    -- Bouton sans nom de la barre du haut, dans la rédaction.
    return 'Taille du texte, ' .. texte
  end
end)
