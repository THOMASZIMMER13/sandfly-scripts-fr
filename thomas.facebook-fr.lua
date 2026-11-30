-- Facebook (com.facebook.katana) pour SandFly : fil épuré et navigation rapide.
-- Adaptation du script Talk Forward de Thomas, enrichie avec des idées du script
-- "Facebook Actions and Skip" d'Atlas (J'aime, Commenter, Partager, publication suivante).

local manifest = {
  id = 'thomas.facebook-fr',
  name = 'Facebook : fil épuré et navigation',
  version = '1.2',
  author = 'Thomas Zimmer (idées ajoutées : Atlas)',
  description = "Masque publicités et suggestions, raccourcit les annonces, et ajoute dans le menu Actions la navigation et les actions sur les publications, les commentaires, la rédaction et les stories.",
  minApiVersion = 6,
  testedApiVersion = 6,
  apps = { 'com.facebook.katana' },
  permissions = { 'screen', 'actions', 'speech', 'input' },
  settings = {
    { key = 'pub', type = 'switch', title = 'Masquer les publications sponsorisées', default = true },
    { key = 'groupes', type = 'switch', title = 'Masquer les suggestions de groupes', default = true },
    { key = 'amis', type = 'switch', title = "Masquer les suggestions d'amis", default = true },
    { key = 'reels', type = 'switch', title = "Masquer les reels proposés dans le fil", default = true },
    { key = 'annonces', type = 'switch', title = 'Raccourcir les annonces', default = true },
  },
  rules = {
    { match = { contains = 'logo Facebook', field = 'contentDescription' }, hide = true },
    { match = { contains = 'Gérer les paramètres de notification', field = 'contentDescription' }, hide = true },
  },
  commands = {
    { id = 'lire', title = 'Lire la publication entière' },
    { id = 'suivante', title = 'Publication suivante' },
    { id = 'precedente', title = 'Publication précédente' },
    { id = 'accueil', title = 'Accueil' },
    { id = 'notifications', title = 'Notifications' },
    { id = 'rechercher', title = 'Rechercher' },
    { id = 'messagerie', title = 'Messagerie' },
  },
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
local function contient(texte, morceau) return texte:find(morceau, 1, true) ~= nil end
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
local function activer(item)
  if not item then return false end
  if essayer(item.click, item) then return true end
  return essayer(item.tap, item) == true
end

local largeur_ecran = nil
local function a_l_ecran(item)
  local b = item and item.bounds
  if not b or b.right <= b.left or b.bottom <= b.top or b.left < 0 then return false end
  if not largeur_ecran then
    local infos = essayer(sf.device.info)
    largeur_ecran = infos and infos.screen and infos.screen.width or nil
  end
  return not largeur_ecran or b.right <= largeur_ecran + 1
end

-- ===== Contenus masqués (selon les réglages) =====
local function desc(texte) return { contains = texte, field = 'contentDescription' } end
-- Bloc du fil qui contient un élément donné. Les listes qui défilent ne sont jamais
-- masquées, sinon le fil entier pourrait disparaître.
local function bloc(requete)
  return { inside = { className = 'RecyclerView' }, scrollable = false, has = requete, hasDepth = 3 }
end

local MARQUE = '(^|· |, )(Sponsorisée|Sponsored)($| ·|,|[.])'
local FILTRES = {
  pub = {
    { match = { matches = MARQUE, field = 'contentDescription' }, hide = true },
    { match = { text = 'Sponsorisée' }, hide = true },
    { match = { text = 'Sponsored' }, hide = true },
    { match = bloc({ text = 'Sponsorisée' }), hide = 'all' },
    { match = bloc({ text = 'Sponsored' }), hide = 'all' },
  },
  groupes = {
    { match = { text = 'Suggestions pour vous' }, hide = true },
    { match = desc('Découvrir plus de groupes'), hide = true },
    { match = bloc({ contentDescription = 'Rejoindre' }), hide = 'all' },
    { match = bloc({ text = 'Rejoindre' }), hide = 'all' },
  },
  amis = {
    { match = desc('Lien permettant d’afficher toutes les suggestions d’amis'), hide = true },
    { match = desc('Supprimer la suggestion d’ami(e)'), hide = true },
    { match = bloc(desc('Supprimer la suggestion d’ami(e)')), hide = 'all' },
  },
  reels = {
    { match = desc('Voir le reel de'), hide = true },
    { match = desc('Masquer le reel'), hide = true },
    { match = bloc(desc('Voir le reel de')), hide = 'all' },
  },
}

local function appliquer_filtres()
  essayer(sf.rules.clear)
  for cle, regles in pairs(FILTRES) do
    if sf.settings.get(cle) then
      for _, regle in ipairs(regles) do essayer(sf.rules.add, regle) end
    end
  end
end
appliquer_filtres()
sf.onSettingChange(function(cle) if FILTRES[cle] then appliquer_filtres() end end)

-- ===== Annonces raccourcies =====
sf.onFocus(function(item, texte)
  if not item or not texte or not sf.settings.get('annonces') then return nil end
  local d = item.contentDescription or ''
  if d:find(', onglet %d+ sur %d+') then
    return (texte:gsub(', onglet %d+ sur %d+', ''))
  end
  if d:find('^Story de ') then
    return (texte:gsub('Story de ', 'Story : ', 1):gsub(', Non vue', '', 1))
  end
  if d:find('^Photo de profil de ') then
    return (texte:gsub('Photo de profil de [^,]+, ', '', 1))
  end
  return nil
end)

-- ===== Navigation =====
local MAX_LIBELLE = 60 -- un libellé long est le contenu d'une publication, pas un bouton

local NAVIGATION = {
  { cle = 'fermer', titre = 'Fermer le menu', desc = { 'Fermer le menu.', 'Close menu' } },
  { cle = 'accueil', titre = 'Accueil', desc = { 'Accueil, onglet', 'Home, tab' } },
  { cle = 'reels', titre = 'Reels', desc = { 'Reels, onglet', 'Reels, tab' } },
  { cle = 'amis', titre = 'Ami(e)s', desc = { 'Ami(e)s, onglet', 'Friends, tab' } },
  { cle = 'groupes', titre = 'Groupes', desc = { 'Groupes, onglet', 'Groups, tab' } },
  { cle = 'notifications', titre = 'Notifications', desc = { 'Notifications, onglet', 'Notifications, tab' } },
  { cle = 'profil', titre = 'Profil', desc = { 'Profil, onglet', 'Profile, tab' } },
  { cle = 'rechercher', titre = 'Rechercher', desc = { 'Rechercher', 'Search' } },
  { cle = 'messagerie', titre = 'Messagerie', desc = { 'Messagerie', 'Messaging' } },
  { cle = 'publier', titre = 'Créer une publication', desc = { 'Créer du contenu' },
    texte = { 'Quoi de neuf ?', "What's on your mind?" } },
  { cle = 'menu', titre = 'Menu', desc = { 'Menu' } },
}
local PAR_CLE = {}
for _, n in ipairs(NAVIGATION) do PAR_CLE[n.cle] = n end

local function bouton_navigation(n)
  local repli = nil
  local requetes = {}
  for _, d in ipairs(n.desc or {}) do requetes[#requetes + 1] = desc(d) end
  for _, t in ipairs(n.texte or {}) do requetes[#requetes + 1] = { text = t } end
  for _, q in ipairs(requetes) do
    for _, item in ipairs(trouver_tout(q, 15)) do
      local libelle = item.contentDescription
      if libelle == nil or libelle == '' then libelle = item.text or '' end
      if #libelle <= MAX_LIBELLE then
        local cible = cliquable(item) or item
        if a_l_ecran(cible) then return cible end
        repli = repli or cible
      end
    end
  end
  return repli
end

local function aller(cle)
  local n = PAR_CLE[cle]
  local cible = attendre(function() return bouton_navigation(n) end, 3000)
  if not cible or not activer(cible) then dire(n.titre .. ', non disponible') end
end

-- ===== Commentaires, nouvelle publication et stories =====
local function libelle_de(item)
  local d = item.contentDescription
  if d == nil or d == '' then d = item.text or '' end
  return d
end

-- Bouton visible et cliquable dont le texte ou la description répond à la requête.
local function bouton_visible(requete, filtre)
  for _, item in ipairs(trouver_tout(requete, 10)) do
    if item.clickable and a_l_ecran(item) and (not filtre or filtre(item)) then return item end
  end
  return nil
end

-- Dans les stories, seuls les vrais boutons comptent, et pas ceux marqués « non disponible ».
local function est_bouton_de_story(item)
  return (item.className or ''):find('Button$') ~= nil
    and not libelle_de(item):lower():find('non disponible', 1, true)
end

local STORY = {
  { titre = 'Story suivante', morceaux = { 'ment suivant' } },
  { titre = 'Story précédente', morceaux = { 'ment précédent' } },
  { titre = 'Répondre à la story', morceaux = { 'Envoyer un message' } },
  { titre = 'Aimer la story', morceaux = { 'Réaction J’aime', "Réaction J'aime" }, phrase = 'J’aime' },
  { titre = 'Partager la story', morceaux = { 'Partager la story' } },
  -- « Fermer le menu » ne doit pas convenir : l'apostrophe est exigée.
  { titre = 'Fermer la story', morceaux = { 'Fermer l’', "Fermer l'", 'Fermer la story' } },
}

local function bouton_de_story(s)
  for _, m in ipairs(s.morceaux) do
    local b = bouton_visible({ contains = m, field = 'contentDescription' }, est_bouton_de_story)
    if b then return b end
  end
  return nil
end

local COMPOSITEUR = {
  { titre = 'Écrire la publication', requete = { textContains = 'Quoi de neuf' }, focus = true },
  { titre = 'Ajouter une photo ou une vidéo', requete = { contentDescription = 'Galerie' } },
  { titre = 'Ajouter un GIF', requete = { contentDescription = 'GIF' } },
  { titre = 'Suivant', requete = { contentDescription = 'Suivant' }, toujours = true,
    absent = "Suivant n'est pas disponible, écris d'abord quelque chose" },
}

local JAIME_COMMENTAIRE = { contains = 'aime sur le commentaire' }
local REPONDRE_COMMENTAIRE = { contains = 'pondre au commentaire' }
local CHAMP_COMMENTAIRE = { contains = 'Rédigez un commentaire' }
local MOTIF_ECRANS = 'aime sur le commentaire|Rédigez un commentaire|ment suivant|Partager la story|^Nouvelle publication$'

-- Ce que montre l'écran, regardé à l'avance.
local ecran = { commentaires = false, champ = false, compositeur = false, story = false,
  ouverte = false, outils = {}, boutons = {} }

-- Une publication ouverte affiche « Fermer » et un titre « Publication de … ».
local ENTETE = { matches = '^Publication de ', field = 'contentDescription' }
local FERMER = { contentDescription = 'Fermer', className = 'Button' }

local function publication_ouverte()
  local fermer = bouton_visible(FERMER)
  if not fermer then return nil end
  local entete = trouver_tout(ENTETE, 1)[1]
  if not entete then return nil end
  return { entete = entete, fermer = fermer }
end

local function lire_ecran()
  local nouveau = { commentaires = false, champ = false, compositeur = false, story = false,
    ouverte = publication_ouverte() ~= nil, outils = {}, boutons = {} }
  for _, item in ipairs(trouver_tout({ matches = MOTIF_ECRANS }, 60)) do
    local l = libelle_de(item)
    if contient(l, 'aime sur le commentaire') then nouveau.commentaires = true end
    if contient(l, 'Rédigez un commentaire') and a_l_ecran(item) then nouveau.champ = true end
    if item.contentDescription == 'Nouvelle publication' then nouveau.compositeur = true end
    if (contient(l, 'ment suivant') or contient(l, 'Partager la story')) and item.clickable
      and est_bouton_de_story(item) then nouveau.story = true end
  end
  if nouveau.compositeur then
    for i, o in ipairs(COMPOSITEUR) do
      nouveau.outils[i] = o.toujours or bouton_visible(o.requete) ~= nil
    end
  end
  if nouveau.story then
    for i, s in ipairs(STORY) do nouveau.boutons[i] = bouton_de_story(s) ~= nil end
  end
  ecran = nouveau
end

-- Plus petit bloc autour de l'élément qui contient un seul « J'aime » de commentaire.
local function bloc_du_commentaire(item)
  local courant, debut = item, sf.clock()
  for _ = 1, 7 do
    -- On s'arrête à la liste des commentaires, et avant la limite des 50 millisecondes :
    -- sinon SandFly ouvrirait le menu sans aucune action du script.
    if not courant or courant.scrollable or sf.clock() - debut >= 20 then return nil end
    local jaime = courant:findAll(JAIME_COMMENTAIRE, 2)
    if #jaime == 1 then return courant, jaime[1] end
    if #jaime > 1 then return nil end
    courant = courant:parent()
  end
  return nil
end

-- Le menu Actions n'a que 50 millisecondes pour répondre : on cherche les boutons à l'avance,
-- en trois recherches sur le fil.
local presents = {}
local MOTIF_DESC = 'Fermer le menu[.]|Close menu|Accueil, onglet|Home, tab|Reels, (onglet|tab)|Ami[(]e[)]s, onglet|Friends, tab|Groupes, onglet|Groups, tab|Notifications, (onglet|tab)|Profil, onglet|Profile, tab|Rechercher|Search|Messagerie|Messaging|Créer du contenu|Menu'

local function actualiser()
  local libelles = {}
  for _, item in ipairs(trouver_tout({ matches = MOTIF_DESC, field = 'contentDescription' }, 60)) do
    local d = item.contentDescription or ''
    if #d <= MAX_LIBELLE then libelles[#libelles + 1] = d:lower() end
  end
  local textes = {}
  for _, item in ipairs(trouver_tout({ matches = "^(Quoi de neuf [?]|What's on your mind[?])$", field = 'text' }, 5)) do
    textes[item.text or ''] = true
  end
  local nouveaux = {}
  for _, n in ipairs(NAVIGATION) do
    for _, d in ipairs(n.desc or {}) do
      local cherche = d:lower()
      for _, l in ipairs(libelles) do
        if l:find(cherche, 1, true) then nouveaux[n.cle] = true break end
      end
    end
    for _, t in ipairs(n.texte or {}) do
      if textes[t] then nouveaux[n.cle] = true end
    end
  end
  presents = nouveaux
  lire_ecran()
end

sf.onContentChange(actualiser)
sf.onWindowChange(actualiser)
sf.onAppEnter(actualiser)

-- ===== Publications =====

local function action_nommee(item, morceaux)
  for _, a in ipairs(item.actions or {}) do
    local l = (a.label or ''):lower()
    for _, m in ipairs(morceaux) do
      if l:find(m, 1, true) then return a.label end
    end
  end
  return nil
end

local MENU_ACTIONS = { 'menu d’actions', "menu d'actions", 'open actions menu' }

local function est_publication(item)
  local d = item.contentDescription or ''
  return contient(d, 'Partagé avec') or contient(d, 'Ouvrir la publication') or contient(d, 'Ouvrir la story')
    or action_nommee(item, MENU_ACTIONS) ~= nil
end

-- Libellés possibles des boutons du menu d'une publication (à confirmer sur le téléphone).
-- On ne touche à rien tant que le menu n'est pas reconnu, pour ne pas viser une autre publication.
local MARQUES_MENU = {
  desc('options pour cette publication'), desc('options for this post'),
  { contentDescription = 'Fermer' }, { contentDescription = 'Close' },
}
-- Un chemin est une suite de boutons à toucher ; chaque étape donne les libellés acceptés.
local VOIR_PLUS = { 'Voir plus d’options pour cette publication', "Voir plus d'options pour cette publication" }
local CHEMINS = {
  aimer = { { 'J’aime', "J'aime", 'Like' } },
  commenter = { { 'Commenter', 'Comment' } },
  partager = { { 'Partager', 'Share' } },
  enregistrer = { VOIR_PLUS, { 'Enregistrer la publication', 'Save post' } },
  lien = { VOIR_PLUS, { 'Plus d’options', "Plus d'options", 'More options' }, { 'Copier le lien', 'Copy link' } },
}

local function bouton_du_menu(libelles)
  return attendre(function()
    for _, libelle in ipairs(libelles) do
      for _, q in ipairs({ { contentDescription = libelle }, { text = libelle } }) do
        for _, item in ipairs(trouver_tout(q, 5)) do
          local c = cliquable(item)
          if c and a_l_ecran(c) then return c end
        end
      end
    end
    return nil
  end, 3000)
end

local function par_le_menu(publication, cle, titre)
  local p = essayer(publication.refresh, publication) or publication
  local nom = action_nommee(p, MENU_ACTIONS)
  local ouvert = nom and essayer(p.perform, p, nom)
  if not ouvert then ouvert = essayer(p.longClick, p) end
  if not ouvert then dire(titre .. ', non disponible') return end
  sf.sleep(500)
  local menu_ouvert = attendre(function()
    for _, q in ipairs(MARQUES_MENU) do
      if trouver_tout(q, 1)[1] then return true end
    end
    return nil
  end, 3000)
  if not menu_ouvert then
    dire(titre .. ' : menu non reconnu, choisis à la main')
    return
  end
  for etape, libelles in ipairs(CHEMINS[cle]) do
    if etape > 1 then sf.sleep(400) end
    local bouton = bouton_du_menu(libelles)
    if not bouton or not activer(bouton) then
      dire(titre .. ' : bouton introuvable dans le menu')
      return
    end
  end
  if cle == 'aimer' then dire("J’aime") end
end

-- Liste principale : la liste la plus extérieure dont les rangées ne sont pas elles-mêmes des listes.
local function liste_de(item)
  local courant, liste, direct = item, nil, nil
  for _ = 1, 40 do
    if not courant then break end
    local parent = courant:parent()
    if parent and (parent.className or ''):find('RecyclerView$')
      and not (courant.className or ''):find('RecyclerView$') then
      liste, direct = parent, courant
    end
    courant = parent
  end
  return liste, direct
end

-- Première publication dans un bloc du fil, jusqu'à 4 niveaux. Les rangées qui contiennent
-- une liste (stories, reels, suggestions) sont sautées.
local function publication_dans(element, niveau)
  niveau = niveau or 0
  if (element.className or ''):find('RecyclerView$') then return nil end
  if est_publication(element) then return element end
  if niveau >= 4 then return nil end
  for _, enfant in ipairs(element:children()) do
    local p = publication_dans(enfant, niveau + 1)
    if p then return p end
  end
  return nil
end

local function changer_de_publication(sens, depart)
  local item = depart or essayer(sf.screen.focused)
  local liste, courant = nil, nil
  if item then liste, courant = liste_de(item) end
  if not liste then dire('Place-toi d’abord sur une publication du fil') return end
  local repere = courant.bounds and courant.bounds.top or 0
  for _ = 1, 4 do
    local blocs = liste:children()
    local meilleur, position = nil, nil
    for _, b in ipairs(blocs) do
      local haut = b.bounds and b.bounds.top or 0
      local dans_le_sens
      if sens > 0 then dans_le_sens = haut > repere else dans_le_sens = haut < repere end
      if dans_le_sens and b ~= courant
        and not (sf.settings.get('pub') and b:find({ matches = MARQUE })) then
        local p = publication_dans(b)
        if p and (not position or (sens > 0 and haut < position) or (sens < 0 and haut > position)) then
          meilleur, position = p, haut
        end
      end
    end
    if meilleur then essayer(meilleur.focus, meilleur) return end
    local defiler = sens > 0 and liste.scrollForward or liste.scrollBackward
    if not essayer(defiler, liste) then break end
    sf.sleep(700)
    liste = essayer(liste.refresh, liste)
    if not liste then break end
    -- Après le défilement, on repart du bord de la liste.
    local b = liste.bounds
    repere = sens > 0 and (b.top - 1) or (b.bottom + 1)
    courant = nil
  end
  dire(sens > 0 and 'Aucune publication plus bas' or 'Aucune publication plus haut')
end

-- ===== Lire une publication entière =====
-- Le fil ne contient qu'un aperçu : la publication est ouverte, son texte est relevé,
-- elle est refermée, puis le texte est lu. La synthèse est coupée pendant ces étapes.

local OUVRIR = { 'dans son intégralité', 'full post' }

local silence = nil
local function se_taire() silence = essayer(sf.feedback.mute, { speech = true }, 10000) end
local function reparler()
  if silence then essayer(silence.release) end
  silence = nil
end

-- Blocs de texte placés avant les boutons J'aime et Commenter (donc pas les commentaires).
local function texte_ouvert()
  local blocs = {}
  for _, item in ipairs(trouver_tout({ matches = '.' }, 200)) do
    local bouton = (item.className or ''):find('Button$') ~= nil
    local l = libelle_de(item)
    if bouton and (l:find('^Bouton J') or l:find('^Commenter') or l:find('^Bouton Partager')) then
      break
    end
    local t = item.text
    if not bouton and t and t:find('%S') and item.clickable and item.longClickable
      and not item.editable then
      blocs[#blocs + 1] = t
    end
  end
  if #blocs == 0 then return nil end
  return table.concat(blocs, '\n')
end

-- Un très long texte est dit en plusieurs morceaux, coupés entre deux mots.
local function decouper(texte, maximum)
  local morceaux = {}
  while #texte > maximum do
    local debut = texte:sub(1, maximum)
    local coupe = debut:match('^.*()\n') or debut:match('^.*() ')
    if not coupe or coupe < maximum // 2 then
      coupe = maximum
      -- Ne jamais couper au milieu d'une lettre accentuée ou d'un émoji.
      while coupe > 1 and (texte:byte(coupe + 1) or 0) & 0xC0 == 0x80 do coupe = coupe - 1 end
    end
    morceaux[#morceaux + 1] = texte:sub(1, coupe)
    texte = texte:sub(coupe + 1)
  end
  if texte:find('%S') then morceaux[#morceaux + 1] = texte end
  return morceaux
end

local function dire_en_entier(titre, texte)
  for i, m in ipairs(decouper(titre .. '. ' .. texte, 3500)) do
    essayer(sf.speak, m, { interrupt = i == 1 })
  end
end

local function publication_autour(item)
  for _ = 1, 6 do
    if not item then return nil end
    if est_publication(item) then return item end
    item = item:parent()
  end
  return nil
end

local function revenir_sur(publication, repere)
  local function retrouver()
    local p = essayer(publication.refresh, publication)
    if p and p.contentDescription == repere then return p end
    p = trouver_tout({ contentDescription = repere }, 1)[1]
    if p then return p end
    local debut = repere:match('^([^,]*,[^,]*)')
    return debut and trouver_tout({ contains = debut, field = 'contentDescription' }, 1)[1] or nil
  end
  for _ = 1, 2 do
    local cible = attendre(retrouver, 1500)
    if not cible then return end
    essayer(cible.focus, cible)
    sf.sleep(700)
    local courant = essayer(sf.screen.focused)
    if courant and courant.contentDescription == cible.contentDescription then return end
  end
end

local function lire_publication(depart)
  local ouverte = publication_ouverte()
  if ouverte then -- Déjà ouverte : on lit, sans rien fermer.
    local texte = attendre(texte_ouvert, 1500)
    if not texte then dire('Pas de texte trouvé dans cette publication') return end
    dire_en_entier(libelle_de(ouverte.entete), texte)
    return
  end
  local publication = publication_autour(depart or essayer(sf.screen.focused))
  if not publication then dire('Place-toi d’abord sur une publication') return end
  local repere = publication.contentDescription or ''
  se_taire()
  local nom = action_nommee(publication, OUVRIR)
  local lance = nom and essayer(publication.perform, publication, nom)
  if not lance then lance = essayer(publication.click, publication) end
  if lance then ouverte = attendre(publication_ouverte, 5000) end
  if not ouverte then
    reparler()
    dire(lance and 'Lecture non disponible pour cette publication' or 'Ouverture non disponible')
    return
  end
  se_taire()
  local texte = attendre(texte_ouvert, 4000)
  if not texte then
    reparler()
    dire('Pas de texte trouvé, la publication reste ouverte')
    return
  end
  se_taire()
  sf.sleep(300) -- laisse la fin du texte se charger
  texte = texte_ouvert() or texte
  local titre = libelle_de(ouverte.entete)
  local fermer = bouton_visible(FERMER) or ouverte.fermer
  if activer(fermer) and attendre(function() return not publication_ouverte() end, 3000) then
    se_taire()
    revenir_sur(publication, repere)
  end
  reparler()
  sf.sleep(100)
  dire_en_entier(titre, texte)
end

-- ===== Menu Actions =====
local function ajouter(liste, titre, premiere, fn)
  liste[#liste + 1] = {
    title = titre,
    first = premiere,
    run = function()
      sf.sleep(300) -- laisse le menu se fermer
      fn()
    end,
  }
end

local function actions_de(item, liste)
  local d = item.contentDescription or ''
  if est_publication(item) then
    ajouter(liste, 'Lire la publication entière', true, function() lire_publication(item) end)
    ajouter(liste, 'Ouvrir la publication', true, function()
      if not essayer(item.click, item) then dire('Ouverture non disponible') end
    end)
    ajouter(liste, "J’aime la publication", true, function() par_le_menu(item, 'aimer', "J’aime") end)
    ajouter(liste, 'Commenter', true, function() par_le_menu(item, 'commenter', 'Commenter') end)
    ajouter(liste, 'Partager', true, function() par_le_menu(item, 'partager', 'Partager') end)
    ajouter(liste, 'Enregistrer la publication', true, function()
      par_le_menu(item, 'enregistrer', 'Enregistrer la publication')
    end)
    ajouter(liste, 'Copier le lien', true, function() par_le_menu(item, 'lien', 'Copier le lien') end)
    ajouter(liste, 'Options de la publication', true, function()
      if not essayer(item.longClick, item) then dire('Options non disponibles') end
    end)
    ajouter(liste, 'Publication suivante', true, function() changer_de_publication(1, item) end)
    ajouter(liste, 'Publication précédente', true, function() changer_de_publication(-1, item) end)
  end

  if contient(d, 'nouvelles publications') or contient(d, 'membres') then
    local epingle = item:find(desc('Épingler le groupe'))
    if epingle then
      ajouter(liste, 'Épingler ou désépingler le groupe', true, function() activer(epingle) end)
    end
    ajouter(liste, 'Menu du groupe', true, function()
      if not essayer(item.longClick, item) then dire('Menu non disponible') end
    end)
  end

  local reel = contient(d, 'Détails de l’onglet Reels')
    or item:find(desc('Détails de l’onglet Reels')) or item:find(desc('Voir les reels de'))
  if reel then
    local jaime = item:find(desc('Bouton J’aime'))
    if jaime and a_l_ecran(jaime) then
      ajouter(liste, "J’aime ce reel", true, function() activer(jaime) end)
    end
    local commentaires = item:find(desc('commentaires'))
    if commentaires and a_l_ecran(commentaires) then
      ajouter(liste, 'Ouvrir les commentaires', true, function() activer(commentaires) end)
    end
  end
end

-- Appuie sur un bouton retenu à l'ouverture du menu, seulement s'il désigne toujours la même chose.
local function appuyer_retenu(bouton, titre, phrase)
  local frais = essayer(bouton.refresh, bouton)
  if not frais or libelle_de(frais) ~= libelle_de(bouton) or not activer(frais) then
    dire(titre .. ', non disponible')
    return
  end
  if phrase then dire(phrase) end
end

local function actions_du_commentaire(item, liste)
  local bloc_trouve, jaime = bloc_du_commentaire(item)
  if not bloc_trouve then return end
  ajouter(liste, 'Aimer le commentaire', true, function()
    appuyer_retenu(jaime, 'Aimer le commentaire', 'J’aime')
  end)
  local repondre = bloc_trouve:find(REPONDRE_COMMENTAIRE)
  if repondre then
    ajouter(liste, 'Répondre au commentaire', true, function()
      appuyer_retenu(repondre, 'Répondre au commentaire')
    end)
  end
end

local function ecrire_commentaire()
  local champ = attendre(function()
    for _, item in ipairs(trouver_tout(CHAMP_COMMENTAIRE, 5)) do
      if a_l_ecran(item) then return item end
    end
    return nil
  end, 2000)
  if not champ or not activer(champ) then dire('Écrire un commentaire, non disponible') return end
  essayer(champ.focus, champ)
end

local function actions_de_l_ecran(item, liste)
  if ecran.ouverte and not (item and est_publication(item)) then
    ajouter(liste, 'Lire la publication entière', true, function() lire_publication(item) end)
  end
  if ecran.commentaires and item then actions_du_commentaire(item, liste) end
  if ecran.champ then ajouter(liste, 'Écrire un commentaire', true, ecrire_commentaire) end
  if ecran.compositeur then
    for i, o in ipairs(COMPOSITEUR) do
      if ecran.outils[i] then
        ajouter(liste, o.titre, true, function()
          local b = bouton_visible(o.requete, function(x) return x.enabled ~= false end)
          if not b or not activer(b) then
            dire(o.absent or (o.titre .. ', non disponible'))
            return
          end
          if o.focus then essayer(b.focus, b) end
        end)
      end
    end
  end
  if ecran.story then
    for i, s in ipairs(STORY) do
      if ecran.boutons[i] then
        ajouter(liste, s.titre, true, function()
          local b = bouton_de_story(s)
          if not b or not activer(b) then dire(s.titre .. ', non disponible') return end
          if s.phrase then dire(s.phrase) end
        end)
      end
    end
  end
end

sf.onActions(function(item)
  local liste = {}
  if item then actions_de(item, liste) end
  actions_de_l_ecran(item, liste)
  for _, n in ipairs(NAVIGATION) do
    -- Pendant la rédaction, « Quoi de neuf ? » est le champ de texte, pas le bouton de création.
    if presents[n.cle] and not (ecran.compositeur and n.cle == 'publier') then
      ajouter(liste, n.titre, false, function() aller(n.cle) end)
    end
  end
  if #liste > 0 then return liste end
  return nil
end)

-- ===== Commandes =====
sf.onCommand('lire', function(event) lire_publication(event.node) end)
sf.onCommand('suivante', function(event) changer_de_publication(1, event.node) end)
sf.onCommand('precedente', function(event) changer_de_publication(-1, event.node) end)
for _, cle in ipairs({ 'accueil', 'notifications', 'rechercher', 'messagerie' }) do
  sf.onCommand(cle, function() aller(cle) end)
end
