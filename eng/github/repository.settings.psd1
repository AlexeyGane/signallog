# Desired state of the GitHub repository settings (ADR 0002 revision 3, ADR 0004).
# Applied by Initialize-GitHubSettings.ps1; -Check lists every difference from GitHub and changes nothing.
# Only the keys listed here are managed; anything else on GitHub is left as it is.
# Snapshot this was built from: GitHub API, 2026-11-07.
@{
    Repository          = 'AlexeyGane/signallog'

    # PATCH /repos/{owner}/{repo}
    Settings            = @{
        allow_squash_merge          = $true
        allow_merge_commit          = $false
        allow_rebase_merge          = $false
        allow_auto_merge            = $false      # the owner merges by hand (change workflow)
        delete_branch_on_merge      = $true
        allow_update_branch         = $true
        squash_merge_commit_title   = 'PR_TITLE'  # the squash commit subject is the Conventional Commits title
        squash_merge_commit_message = 'PR_BODY'
        web_commit_signoff_required = $false      # commits are signed instead (gpg.format ssh)
        has_issues                  = $true
        has_wiki                    = $false
        has_projects                = $false
        has_discussions             = $false
    }

    # security_and_analysis in PATCH /repos/{owner}/{repo}
    SecurityAndAnalysis = @{
        secret_scanning                 = 'enabled'
        secret_scanning_push_protection = 'enabled'
        dependabot_security_updates     = 'enabled'
    }

    # PUT /repos/{owner}/{repo}/actions/permissions/workflow
    WorkflowPermissions = @{
        default_workflow_permissions     = 'read'
        can_approve_pull_request_reviews = $false
    }

    # PUT /repos/{owner}/{repo}/actions/permissions (ADR 0004 revision 1). The policy that requires a full-length
    # commit SHA stays on: a workflow onboarded to .github/workflows/actions.lock satisfies it with tags, and a
    # workflow that is not onboarded still fails on a tag or branch.
    ActionsPermissions  = @{
        enabled              = $true
        allowed_actions      = 'all'
        sha_pinning_required = $true
    }

    # Actions policies of the repository, matched by name: POST and PUT /repos/{owner}/{repo}/actions/policies
    # (ADR 0004 revision 1). Require lockfile blocks a run of any workflow that is not onboarded to the lockfile.
    # The REST reference documents no require_lockfile rule yet; the body below is what GET returned for the
    # policy created in the repository settings on 2026-12-17.
    ActionsPolicies     = @(
        @{
            name        = 'Require lockfile'
            enforcement = 'active'
            conditions  = @{ workflow_path = @{ include = @('~ALL'); exclude = @() } }
            rules       = @(@{ type = 'require_lockfile' })
        }
    )

    # PUT /repos/{owner}/{repo}/pages (GitHub Pages built by the docs workflow, ADR 0020)
    Pages               = @{
        build_type = 'workflow'
    }

    # PUT /repos/{owner}/{repo}/environments/{name}, plus its deployment branch policies (POST and DELETE
    # .../deployment-branch-policies). The Azure identity of each environment trusts only the jobs of the GitHub
    # Environment of the same name, and the environment admits only the listed branches (ADR 0016 revision 2).
    # A deployment to prod waits for the owner to approve it (ADR 0016); the owner may approve a run that the owner
    # started, because the owner is the only reviewer. prod-plan previews a pull request with an identity that only
    # reads, so it admits any branch and asks no one. prod-code publishes the code of the function apps with an identity
    # that can change no resource, so it admits only main and asks no one (ADR 0023); prod-web uploads the web UI in
    # the same way. Reviewers are user IDs
    # (gh api users/AlexeyGane --jq .id).
    # Wait timers are not managed. The secrets AZURE_* are written by eng/azure/Deploy-AzureSubscription.ps1.
    Environments        = @(
        @{
            name                     = 'prod'
            deployment_branch_policy = @{ protected_branches = $false; custom_branch_policies = $true }
            branch_policies          = @('main')
            reviewers                = @(30959257)
            prevent_self_review      = $false
        }
        @{
            name                     = 'prod-plan'
            deployment_branch_policy = $null
            branch_policies          = @()
            reviewers                = @()
        }
        @{
            name                     = 'prod-code'
            deployment_branch_policy = @{ protected_branches = $false; custom_branch_policies = $true }
            branch_policies          = @('main')
            reviewers                = @()
        }
        @{
            name                     = 'prod-web'
            deployment_branch_policy = @{ protected_branches = $false; custom_branch_policies = $true }
            branch_policies          = @('main')
            reviewers                = @()
        }
    )

    # PUT /repos/{owner}/{repo}/rulesets/{id}, found by name (POST when missing)
    Rulesets            = @(
        @{
            name          = 'main-protection'
            target        = 'branch'
            enforcement   = 'active'
            bypass_actors = @()
            conditions    = @{ ref_name = @{ include = @('~DEFAULT_BRANCH'); exclude = @() } }
            rules         = @(
                @{ type = 'deletion' }
                @{ type = 'non_fast_forward' }
                @{ type = 'required_linear_history' }
                @{
                    type       = 'pull_request'
                    parameters = @{
                        # A solo owner cannot approve their own pull request; the review gate replaces approval:
                        # the workflow review-threads opens a thread per changed file and every thread must be resolved
                        required_approving_review_count                 = 0
                        dismiss_stale_reviews_on_push                   = $false
                        required_reviewers                              = @()
                        require_code_owner_review                       = $false
                        require_last_push_approval                      = $false
                        required_review_thread_resolution               = $true
                        # "Additional approval for unattributed Copilot pull requests" (GitHub default; no effect with
                        # 0 approvals, ADR 0002 revision 2)
                        require_extra_approval_for_unattributed_changes = $true
                        allowed_merge_methods                           = @('squash')
                    }
                }
                @{
                    type       = 'required_status_checks'
                    parameters = @{
                        strict_required_status_checks_policy = $false
                        do_not_enforce_on_create             = $false
                        # Jobs of ci.yml and review-threads.yml (GitHub Actions app 15368). review-threads is required so
                        # that a pull request cannot be merged before the threads for its latest push exist; web
                        # checks the web UI (TypeScript coding standard, NFR-SEC-03).
                        required_status_checks               = @(
                            @{ context = 'pr-title'; integration_id = 15368 }
                            @{ context = 'build'; integration_id = 15368 }
                            @{ context = 'web'; integration_id = 15368 }
                            @{ context = 'review-threads'; integration_id = 15368 }
                        )
                    }
                }
            )
        }
    )
}
