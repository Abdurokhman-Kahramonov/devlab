# Find leaked secrets and make them worthless

Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

"I pushed a password by mistake, but I removed it right away." You hear this twice in one week at
`acme/hello`, and everybody can read that repository. Git forgets nothing: the old commits still
have it.

Find out what has leaked, make it worthless, and let the pipeline stop the next one before it gets
to `main`.

| | |
|---|---|
| Web page | `http://<address of the VM ci>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/hello`; your clone is in `~/hello`. `main` is protected: changes come in by pull request, and the job `test` has to be green |
| `deployer` | The account the pipeline pushes images with. Its token is in the repository's secret `REGISTRY_TOKEN` |
| Scanner | **gitleaks**, installed for you and for the pipeline |

## Your task
1. Scan the **whole history** with gitleaks. Write every finding into `~/answers/leaks.txt`, one line
   each: the **commit**, the **file** and the name of the **rule**, for example
   `1a2b3c4 path/to/file name-of-the-rule`.
2. Not every finding is a real secret. Two are, and both belong to `deployer`. **Rotate** them: give
   the account a new password, delete the leaked token, make a new one and store it as
   `REGISTRY_TOKEN`. The pipeline must still be able to push images. Don't delete the account.
3. One finding is a **fake** that a test needs. Tell gitleaks to ignore this one finding, not its whole
   file and not its rule.
4. Add a job **`secrets`** to `.github/workflows/ci.yml` that looks for secrets in the commits of
   every **pull request**. A pull request with a secret must be red, and the server must refuse to
   merge it. The rules of `main` that are there already stay. (You are an administrator here, so the
   page of a red pull request still offers you to merge it by force. Everybody else can't.)

Don't rewrite the history: others have a copy of it, and so might a thief.

## Done when
- `leaks.txt` has all findings, and only those.
- The old token and the old password of `deployer` are refused, and the pipeline of `main` can push
  its image with the new token.
- gitleaks on `main` no longer reports the fake.
- A pull request without a secret is green and can be merged.
- `main` still takes no direct push, and no pull request whose job `test` is red.
- A pull request with a secret is red and can't be merged, also if it is another key in the file of
  the fake, and also if a later commit of the same pull request takes the secret out again.

(The check opens pull requests of its own and takes them away again. It never merges anything. Merge
your own pull request before you click Check.)

## Commands you'll use
`gitleaks git`, `git show`, `git log`, `git switch -c`, `git push`, `nano`; the web page for the
password, the tokens, the secret and the protection of `main`.
