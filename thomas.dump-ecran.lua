-- Dump de l'écran pour SandFly.
-- La commande lit l'arborescence de l'écran affiché (la même que « Copier l'arborescence
-- de l'écran ») et l'écrit dans un nouveau fichier, dans Téléchargements/dumps.
-- Le presse-papiers n'est pas utilisé.

local manifest = {
  id = 'thomas.dump-ecran',
  name = "Dump de l'écran",
  version = '1.1',
  author = 'Thomas Zimmer',
  description = "Enregistre l'arborescence de l'écran affiché dans un nouveau fichier, dans le dossier Téléchargements/dumps.",
  minApiVersion = 6,
  testedApiVersion = 6,
  permissions = { 'speech', 'java' },
  commands = {
    { id = 'dump', title = "Enregistrer un dump de l'écran" },
  },
}

local ATTENTE = 500 -- millisecondes, le temps qu'un menu de SandFly se ferme

local function dire(texte) sf.speak(texte, { interrupt = true }) end

-- Texte de l'arborescence, ou nil s'il n'y a pas de fenêtre à lire.
-- ItemInspector est la partie de SandFly qui sert à « Copier l'arborescence de l'écran ».
local function lire_arborescence()
  -- SandFly a renomme ses classes internes : on essaie les noms actuels, puis les anciens.
  local function essayer(...)
    for _, nom in ipairs({...}) do
      local ok, classe = pcall(java.import, nom)
      if ok and classe ~= nil then return classe end
    end
    error('classe introuvable : ' .. tostring((...)))
  end
  local classe_service = essayer('io.github.aaron_gh.sandfly.screenreader.SandFlyService',
    'com.google.android.accessibility.talkback.TalkBackService')
  local service = classe_service:getInstance()
  local inspecteur = essayer('io.github.aaron_gh.sandfly.screenreader.scripting.ItemInspector',
    'com.google.android.accessibility.talkback.scripting.ItemInspector')
  local resultat = inspecteur:screenTree(service, nil)
  if resultat == nil then return nil end
  return inspecteur:treeText(resultat:getFirst())
end

local function dossier_dumps()
  local environnement = java.import('android.os.Environment')
  local telechargements = environnement:getExternalStoragePublicDirectory(environnement.DIRECTORY_DOWNLOADS)
  return telechargements:getAbsolutePath() .. '/dumps'
end

-- Écrit le texte dans un nouveau fichier, sans jamais en remplacer un.
local function enregistrer(texte)
  local File = java.import('java.io.File')
  local dossier = dossier_dumps()
  java.new(File, dossier):mkdirs()
  local base = dossier .. '/dump-' .. os.date('%Y%m%d-%H%M%S')
  local chemin, numero = base .. '.txt', 1
  while java.new(File, chemin):exists() do
    numero = numero + 1
    chemin = base .. '-' .. numero .. '.txt'
  end
  local sortie = java.new(java.import('java.io.FileWriter'), chemin)
  sortie:write(texte)
  sortie:close()
  return chemin
end

local occupe = false

local function faire_un_dump()
  sf.sleep(ATTENTE)
  local ok, texte = pcall(lire_arborescence)
  if not ok then
    sf.log.error('lecture impossible : ' .. tostring(texte))
    dire("Dump impossible : l'écran n'a pas pu être lu")
    return
  end
  if texte == nil then
    dire('Dump impossible : aucune fenêtre à lire')
    return
  end
  local elements = select(2, ('\n' .. texte):gsub('\nlevel %d+:', ''))
  local ecrit, chemin = pcall(enregistrer, 'date: ' .. os.date('%d/%m/%Y %H:%M:%S') .. '\n' .. texte .. '\n')
  if not ecrit then
    sf.log.error('enregistrement impossible : ' .. tostring(chemin))
    dire("Dump impossible : le fichier n'a pas pu être enregistré")
    return
  end
  sf.log('dump enregistré : ' .. chemin)
  dire('Dump enregistré, ' .. elements .. (elements > 1 and ' éléments' or ' élément'))
end

sf.onCommand('dump', function()
  if occupe then return end
  occupe = true
  local ok, erreur = pcall(faire_un_dump)
  occupe = false
  if not ok then error(erreur, 0) end
end)
