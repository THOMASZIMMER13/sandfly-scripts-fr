#!/usr/bin/env python3
"""Publie sur GitHub les scripts modifiés.

1. Compare chaque script de ton dossier avec la version publiée (liste : scripts.json).
2. Augmente le numéro de version quand tu as modifié un script sans le faire.
3. Vérifie les fichiers.
4. Les envoie sur la branche « main », celle que lit SandFly, seulement si tout est correct.

Option --simuler : montre ce qui serait publié, sans rien écrire ni envoyer.
"""
import json
import pathlib
import re
import subprocess
import sys

import verifier

RACINE = pathlib.Path(__file__).resolve().parent.parent
LISTE = RACINE / "outils" / "scripts.json"


class Arret(Exception):
    pass


def lancer(*args, verifie=True):
    try:
        r = subprocess.run(args, cwd=RACINE, capture_output=True, text=True,
                           encoding="utf-8", errors="replace")
    except FileNotFoundError:
        raise Arret("Programme introuvable : " + args[0])
    if verifie and r.returncode != 0:
        raise Arret("La commande « %s » a échoué.\n%s" % (" ".join(args), (r.stderr or r.stdout).strip()))
    return r


def git(*args, **k):
    return lancer("git", *args, **k).stdout.strip()


def lire_texte(fichier):
    return fichier.read_bytes().decode("utf-8-sig").replace("\r\n", "\n")


def version_suivante(version):
    """Ajoute 1 au dernier nombre : 1.2 donne 1.3, 1.8.0-lua donne 1.8.1-lua."""
    m = list(re.finditer(r"\d+", version))
    if not m:
        raise Arret("Version sans nombre : " + version)
    d = m[-1]
    return version[:d.start()] + str(int(d.group()) + 1) + version[d.end():]


def changer_version(texte, nouvelle):
    bloc = verifier.bloc_manifeste(texte)
    m = verifier.motif_champ("version").search(bloc)
    nouveau = bloc[:m.start(2)] + nouvelle + bloc[m.end(2):]
    return texte.replace(bloc, nouveau, 1)


def preparer():
    """Les scripts à publier. Rien n'est écrit tant qu'un problème subsiste."""
    changements, problemes, remarques = [], [], []
    for entree in json.loads(LISTE.read_text(encoding="utf-8")):
        source = (RACINE / entree["source"]).resolve()
        cible = RACINE / entree["publie"]
        nom = source.name
        if not source.is_file():
            problemes.append("%s : fichier introuvable (%s)" % (nom, source))
            continue
        try:
            texte = lire_texte(source)
            ancien = lire_texte(cible) if cible.is_file() else None
            if texte == ancien:
                continue
            infos = verifier.lire(texte)
            if cible.name != infos["id"] + ".lua":
                raise ValueError("l'identifiant a changé (%s), le fichier publié est %s" % (infos["id"], cible.name))
            augmente = False
            if ancien is not None:
                avant = verifier.lire(ancien)
                ordre = verifier.comparer(infos["version"], avant["version"])
                if ordre < 0:
                    raise ValueError("la version publiée (%s) est plus récente que ton fichier (%s)"
                                     % (avant["version"], infos["version"]))
                if ordre == 0:
                    infos["version"] = version_suivante(infos["version"])
                    texte = changer_version(texte, infos["version"])
                    augmente = True
                if infos["author"] != avant["author"]:
                    remarques.append("%s : l'auteur a changé, SandFly ne le mettra plus à jour tout seul." % nom)
                ajoutees = infos["permissions"] - avant["permissions"]
                if ajoutees:
                    remarques.append("%s : nouvelles autorisations (%s), SandFly demandera ton accord."
                                     % (nom, ", ".join(sorted(ajoutees))))
        except (ValueError, UnicodeDecodeError) as e:
            problemes.append("%s : %s" % (nom, e))
            continue
        changements.append({"source": source, "cible": cible, "texte": texte,
                            "id": infos["id"], "version": infos["version"], "augmente": augmente})
    if problemes:
        raise Arret("Rien n'a été publié.\n" + "\n".join(problemes))
    return changements, remarques


def ecrire(changements):
    """Écrit les fichiers à publier et rend leur contenu précédent."""
    avant = {}
    for c in changements:
        if c["augmente"]:
            # Le numéro est aussi reporté dans ton fichier, en gardant ses fins de ligne.
            brut = c["source"].read_bytes()
            sortie = c["texte"].replace("\n", "\r\n") if b"\r\n" in brut else c["texte"]
            c["source"].write_bytes(sortie.encode("utf-8"))
        cible = c["cible"]
        avant[cible] = cible.read_bytes() if cible.is_file() else None
        cible.write_bytes(c["texte"].encode("utf-8"))
    return avant


def restaurer(avant):
    for fichier, contenu in avant.items():
        if contenu is None:
            fichier.unlink()
        else:
            fichier.write_bytes(contenu)


def confirmer(question):
    try:
        return input(question + " Tape o puis Entrée pour oui : ").strip().lower() in ("o", "oui")
    except EOFError:
        return False


def publier(simuler):
    if git("rev-parse", "--abbrev-ref", "HEAD") != "main":
        raise Arret("Le dépôt n'est pas sur la branche main.")
    git("fetch", "origin")
    if lancer("git", "merge", "--ff-only", "origin/main", verifie=False).returncode != 0:
        # Des envois en attente et des changements sur GitHub en même temps.
        raise Arret("Ton dépôt et celui de GitHub ont divergé. Demande de l'aide avant de continuer.")
    changements, remarques = preparer()
    for r in remarques:
        print("Attention. " + r)
    if simuler:
        for c in changements:
            print("Serait publié : %s version %s" % (c["id"], c["version"]))
        if not changements:
            print("Aucun script modifié.")
        return
    if not changements and git("rev-parse", "HEAD") == git("rev-parse", "origin/main"):
        print("Rien à publier : GitHub est déjà à jour.")
        return
    avant = ecrire(changements)
    try:
        controle = verifier.controle_lua()
        print("Vérification des scripts.")
        erreurs = verifier.verifier("origin/main", controle, bavard=False)
        if erreurs:
            raise Arret("\n".join("ERREUR " + e for e in erreurs)
                        + "\nRien n'a été publié. Corrige le script puis relance.")
        if not controle:
            print("Attention : la syntaxe Lua ne peut pas être vérifiée sur cet ordinateur.")
            if not confirmer("Publier quand même ?"):
                raise Arret("Rien n'a été publié.")
    except BaseException:
        restaurer(avant)
        raise
    if changements:
        git("add", "--", *[c["cible"].name for c in changements])
        if lancer("git", "diff", "--cached", "--quiet", verifie=False).returncode != 0:
            message = "Mise à jour : " + ", ".join("%s %s" % (c["id"], c["version"]) for c in changements)
            git("commit", "-m", message)
    git("push", "origin", "HEAD:main")
    for c in changements:
        print("Publié : %s version %s" % (c["id"], c["version"]))
    print("Terminé. Sur le téléphone : réglages SandFly, Scripts, Rechercher des mises à jour.")


def main():
    for flux in (sys.stdout, sys.stderr):
        flux.reconfigure(errors="replace")
    try:
        publier("--simuler" in sys.argv[1:])
    except Arret as e:
        print(e)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
