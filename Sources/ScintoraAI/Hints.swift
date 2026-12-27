// What common commands take, in a few words each. One line per hint: the command, what can be added, and what that does.
import Foundation

enum Hints {
    struct Hint: Sendable { let word: String, what: String }
    /// "git commit" → its flags, "git" → its subcommands.
    static let all: [String: [Hint]] = {
        var d: [String: [Hint]] = [:]
        for l in text.split(separator: "\n") { let p = l.split(separator: "|", maxSplits: 1).map(String.init), w = p[0].split(separator: " ").map(String.init); guard w.count > 1, p.count == 2 else { continue }; d[w.dropLast().joined(separator: " "), default: []].append(Hint(word: w.last!, what: p[1])) }
        return d
    }()
    static let text = """
    git status|Show what has changed
    git add|Mark changes for the next commit
    git commit|Save the marked changes
    git push|Send commits to the server
    git pull|Bring in commits from the server
    git fetch|Download news without changing files
    git switch|Go to another branch
    git checkout|Go to a branch or bring back files
    git branch|List, make or delete branches
    git merge|Join another branch into this one
    git rebase|Put your commits on top of others
    git diff|Show changes line by line
    git log|Show the commits
    git show|Show one commit
    git stash|Put changes aside
    git restore|Bring back files
    git reset|Undo commits or marks
    git revert|Undo a commit with a new one
    git clone|Download a repository
    git init|Start a repository here
    git remote|Servers of this repository
    git tag|Names for commits
    git blame|Who changed each line
    git cherry-pick|Take over one commit
    git worktree|Several folders for one repository
    git clean|Delete files that git does not know
    git status -sb|Short, with the branch
    git add -A|Everything that changed
    git add -p|Choose piece by piece
    git commit -m|Write the message here
    git commit -a|Take every changed file
    git commit --amend|Change the last commit
    git push -u|Remember the branch on the server
    git push --force-with-lease|Replace, unless others have pushed
    git push --tags|Send tags too
    git pull --rebase|Put your commits on top
    git switch -c|Make a new branch
    git checkout -b|Make a new branch
    git branch -a|Also those on the server
    git branch -d|Delete a merged branch
    git diff --staged|What is marked for the commit
    git diff --stat|Only how much changed
    git log --oneline|One line each
    git log --graph|Draw the branches
    git log -p|With the changes
    git stash pop|Bring the changes back
    git stash list|What was put aside
    git reset --soft|Keep the changes marked
    git reset --hard|Throw the changes away
    git remote -v|With addresses
    git rebase -i|Choose what happens to each commit
    git rebase --continue|Go on after a conflict
    git rebase --abort|Go back to how it was
    swift build|Build the package
    swift test|Run the tests
    swift run|Build and run
    swift package|Work with the package
    swift format|Tidy the source
    swift repl|Try Swift line by line
    swift build -c|debug or release
    swift build --show-bin-path|Where the products are
    swift build --product|Build only this one
    swift test --filter|Only tests with this name
    swift test --parallel|Several at once
    swift package init|Start a package here
    swift package resolve|Get the dependencies
    swift package update|Update the dependencies
    swift package clean|Delete what was built
    swift package describe|Show its parts
    brew install|Install a program
    brew uninstall|Remove a program
    brew upgrade|Update programs
    brew update|Update the list of programs
    brew search|Look for a program
    brew info|About a program
    brew list|What is installed
    brew outdated|What can be updated
    brew services|Programs in the background
    brew cleanup|Delete old downloads
    brew doctor|Look for problems
    brew tap|Add a source of programs
    brew bundle|Install from a Brewfile
    brew install --cask|An app with windows
    brew list --cask|Only apps with windows
    brew list --versions|With versions
    brew upgrade --greedy|Also apps that update themselves
    brew services list|What is running
    brew services start|Start now and at login
    brew services stop|Stop and do not start again
    brew services restart|Start again
    docker ps|Running containers
    docker run|Start a new container
    docker exec|Run something in a container
    docker logs|What a container wrote
    docker images|Images on this Mac
    docker build|Make an image
    docker pull|Download an image
    docker push|Send an image
    docker stop|Stop a container
    docker start|Start a container again
    docker rm|Remove a container
    docker rmi|Remove an image
    docker compose|Several containers together
    docker volume|Stored data
    docker network|Networks between containers
    docker system|Space and cleaning up
    docker inspect|Everything about it
    docker ps -a|Stopped ones too
    docker run -d|In the background
    docker run -it|With a terminal
    docker run --rm|Remove it when it ends
    docker run -p|Open a port, 8080:80
    docker run -v|Share a folder
    docker run -e|Set a variable
    docker run --name|Give it a name
    docker exec -it|With a terminal
    docker logs -f|Keep showing
    docker logs --tail|Only the last lines
    docker build -t|Name of the image
    docker compose up|Start all
    docker compose down|Stop and remove all
    docker compose logs|What they wrote
    docker compose ps|What is running
    docker compose build|Make the images
    docker compose up -d|In the background
    docker system df|Space in use
    docker system prune|Delete what is not used
    ssh -p|Port of the server
    ssh -i|Key file
    ssh -L|Bring a port of the server here
    ssh -R|Give a port of this Mac to the server
    ssh -N|Only forward, no shell
    ssh -A|Use your keys from there
    ssh -J|Go through another server
    ssh -t|With a terminal
    ssh -v|Say what happens
    find -name|Name, may hold *
    find -iname|Name, capitals or not
    find -type|f for files, d for folders
    find -mtime|Changed in the last n days, -7
    find -mmin|Changed in the last n minutes
    find -size|Size, +100M for larger
    find -maxdepth|Limit how many folders deep to look
    find -not|The opposite of what follows
    find -path|Whole path, may hold *
    find -newer|Newer than this file
    find -empty|Empty files or folders
    find -exec|Run something with each file
    find -print0|For xargs -0
    find -delete|Delete what is found
    ls -l|With size and date
    ls -a|Hidden ones too
    ls -h|Sizes that are easy to read
    ls -t|Newest first
    ls -S|Largest first
    ls -R|Folders inside too
    ls -G|In colour
    grep -r|All files in the folder
    grep -i|Capitals or not
    grep -n|With line numbers
    grep -v|Lines without it
    grep -l|Only names of files
    grep -c|Only how many
    grep -E|Extended patterns
    grep -w|Whole words
    grep -A|Lines after it
    grep -B|Lines before it
    curl -L|Follow to the new address
    curl -o|Save as this file
    curl -O|Save with its own name
    curl -I|Only the headers
    curl -s|Without progress
    curl -H|Add a header
    curl -d|Send this
    curl -X|GET, POST, PUT or DELETE
    curl -v|Say what happens
    tar -xzf|Unpack a .tar.gz
    tar -czf|Make a .tar.gz
    tar -tf|Show what is inside
    tar -C|In this folder
    du -sh|Total size
    du -hd|Sizes this many folders deep
    df -h|Free space
    ps aux|Everything that runs
    ps -ef|Everything, with parents
    lsof -i|What uses the network
    lsof -nP|Numbers instead of names
    kill -9|End at once
    kill -15|Ask it to end
    chmod +x|Let it be run
    chmod -R|Everything inside too
    mkdir -p|Also the folders above
    cp -R|Folders too
    cp -n|Never replace
    cp -i|Ask before replacing
    mv -i|Ask before replacing
    mv -n|Never replace
    rm -i|Ask for each
    rm -r|Folders too
    rm -f|Without asking
    rsync -av|Everything, and say what
    rsync -n|Only show what would happen
    rsync --delete|Delete what the source lacks
    rsync --progress|Show progress
    tail -f|Keep showing what is added
    tail -n|This many lines
    head -n|This many lines
    sort -n|By number
    sort -r|The other way round
    sort -h|By size such as 2K and 1G
    sort -u|Each once
    npm install|Install packages
    npm run|Run a script of the project
    npm test|Run the tests
    npm start|Start the project
    npm init|Start a project here
    npm update|Update packages
    npm install -D|Only for development
    npm install -g|For every project
    xcodebuild -scheme|What to build
    xcodebuild -list|Show schemes and targets
    xcodebuild -configuration|Debug or Release
    xcodebuild -showsdks|Installed SDKs
    tmux new|A new session
    tmux attach|Go back to a session
    tmux ls|Show the sessions
    diskutil list|Show the disks
    diskutil info|About a disk
    open -a|With this app
    open -R|Show it in Finder
    defaults read|Show settings of an app
    defaults write|Change a setting
    launchctl list|Background services
    pmset -g|Show power settings
    python3 -m|Run a module
    python3 -c|Run this text
    """
}
