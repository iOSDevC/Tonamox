import Foundation

// MARK: - Containers

extension DataLossRules {
    private static let dockerSyntax = OptionSyntax(
        valuedOptions: "--config -c --context -H --host -l --log-level --tlscacert --tlscert --tlskey --connection "
            + "--url --root --runroot --identity --storage-driver --storage-opt --cgroup-manager"
    )
    private static let composeSyntax = OptionSyntax(
        valuedOptions: "-f --file -p --project-name --profile --env-file --project-directory --ansi --parallel "
            + "--progress"
    )
    private static let composeDownSyntax = OptionSyntax(valuedOptions: "-t --timeout --rmi")
    private static let kubectlSyntax = OptionSyntax(
        valuedOptions: "-n --namespace --context --cluster --user --kubeconfig -s --server --token --as --as-group "
            + "--as-uid --certificate-authority --client-certificate --client-key --cache-dir --request-timeout "
            + "--tls-server-name -v --vmodule -l --selector -f --filename -k --kustomize -o --output --field-selector "
            + "--grace-period --timeout"
    )
    private static let helmSyntax = OptionSyntax(
        valuedOptions: "-n --namespace --kube-context --kubeconfig --kube-apiserver --kube-token --kube-as-user "
            + "--kube-as-group --kube-ca-file --registry-config --repository-config --repository-cache --timeout "
            + "--description"
    )
    private static let helmDeletions: Set<String> = ["uninstall", "delete", "del", "un"]

    static func deletesContainers(_ tool: ToolInvocation) -> Bool {
        switch tool.name {
        case "docker", "podman":
            let rest = skippingOptions(tool.arguments, dockerSyntax)
            guard let verb = rest.first else { return false }
            return verb == "compose" ? composeDeletes(rest.dropFirst()) : dockerDeletes(verb, rest.dropFirst())
        case "docker-compose", "podman-compose":
            return composeDeletes(tool.arguments)
        case "kubectl", "oc":
            return deletes(tool, syntax: kubectlSyntax, verbs: ["delete"])
        case "helm":
            return deletes(tool, syntax: helmSyntax, verbs: helmDeletions)
        default:
            return false
        }
    }

    private static func deletes(_ tool: ToolInvocation, syntax: OptionSyntax, verbs: Set<String>) -> Bool {
        let parsed = ParsedArguments(tool.arguments, syntax: syntax)
        guard let verb = parsed.operands.first, verbs.contains(verb) else { return false }
        return !parsed.isOn("--dry-run")
    }

    /// `docker rmi` stays quiet: an image holds no data and is downloaded or built again.
    private static func dockerDeletes(_ verb: String, _ arguments: ArraySlice<String>) -> Bool {
        let action = arguments.first ?? ""
        switch verb {
        case "volume":
            return ["rm", "remove", "prune"].contains(action)
        case "system":
            return action == "prune" || action == "reset"
        case "image":
            return action == "prune"
        case "container":
            return action == "prune" || (["rm", "remove"].contains(action) && forcesRemoval(arguments.dropFirst()))
        case "rm":
            return forcesRemoval(arguments)
        default:
            return false
        }
    }

    private static func forcesRemoval(_ arguments: ArraySlice<String>) -> Bool {
        ParsedArguments(arguments).has("f", "--force")
    }

    private static func composeDeletes(_ arguments: ArraySlice<String>) -> Bool {
        let rest = skippingOptions(arguments, composeSyntax)
        guard rest.first == "down" else { return false }
        let global = ParsedArguments(arguments[..<rest.startIndex], syntax: composeSyntax)
        let down = ParsedArguments(rest.dropFirst(), syntax: composeDownSyntax)
        return down.has("v", "--volumes") && !down.isOn("--dry-run") && !global.isOn("--dry-run")
    }
}

// MARK: - Cloud

extension DataLossRules {
    private static let awsSyntax = OptionSyntax(
        valuedOptions: "--profile --region --output --endpoint-url --query --ca-bundle --color --cli-read-timeout "
            + "--cli-connect-timeout --cli-binary-format"
    )
    private static let pulumiSyntax = OptionSyntax(
        valuedOptions: "-C --cwd -s --stack --color --config-file -m --message -p --parallel -t --target -v --verbose "
            + "--profiling --tracing"
    )
    private static let gcloudSyntax = OptionSyntax(
        valuedOptions: "--project --account --configuration --billing-project --impersonate-service-account --format "
            + "--verbosity --zone --region --location --filter --flags-file --access-token-file --secret --message "
            + "--topic --cluster --service --instance --database --network --subnet --image --service-account --member "
            + "--role --labels --description"
    )
    private static let gcloudTracks: Set<String> = ["alpha", "beta", "preview"]
    private static let gcloudDeletions: Set<String> = [
        "delete", "delete-access-config", "delete-instances", "delete-signed-url-key", "bulk-delete",
    ]
    private static let azSyntax = OptionSyntax(valuedOptions: "-o --output --subscription --query")
    private static let azGlobalOptions = azSyntax.valued.union(["--debug", "--verbose", "--only-show-errors"])
    private static let gsutilSyntax = OptionSyntax(valuedOptions: "-o -h -i -u")
    private static let gsutilRsyncSyntax = OptionSyntax(valuedOptions: "-x -y")
    private static let ghSyntax = OptionSyntax(valuedOptions: "-R --repo --hostname")
    /// Verbs after which a `delete` is the name of something.
    private static let otherCloudVerbs: Set<String> = [
        "list", "describe", "show", "get", "create", "update", "set", "add", "run", "deploy", "call", "submit", "ssh",
        "scp", "cp", "copy", "start", "stop", "restart", "resume", "pause", "query", "invoke", "execute", "login",
        "read", "access", "publish", "pull", "enable", "disable",
    ]

    static func deletesInCloud(_ tool: ToolInvocation) -> Bool {
        switch tool.name {
        case "terraform", "tofu":
            return terraformDestroys(tool.arguments)
        case "pulumi":
            let parsed = ParsedArguments(tool.arguments, syntax: pulumiSyntax)
            guard let verb = parsed.operands.first else { return false }
            return ["destroy", "down", "dn"].contains(verb) && !parsed.isOn("--preview-only")
        case "aws":
            return awsDeletes(tool.arguments)
        case "gcloud":
            return gcloudDeletes(ParsedArguments(tool.arguments, syntax: gcloudSyntax))
        case "az":
            return azDeletes(tool.arguments)
        case "gsutil":
            return gsutilDeletes(skippingOptions(tool.arguments, gsutilSyntax))
        case "gh":
            return operands(tool, ghSyntax).starts(with: ["repo", "delete"])
        default:
            return false
        }
    }

    /// Terraform's long options have one dash: `-destroy`, `-chdir=dir`.
    private static func terraformDestroys(_ arguments: ArraySlice<String>) -> Bool {
        let rest = arguments.drop { $0.hasPrefix("-") }
        guard rest.first == "apply" else { return rest.first == "destroy" }
        return rest.contains { ["-destroy", "--destroy", "-destroy=true", "--destroy=true"].contains($0) }
    }

    private static func awsDeletes(_ arguments: ArraySlice<String>) -> Bool {
        let parsed = ParsedArguments(arguments, syntax: awsSyntax)
        guard parsed.operands.count > 1 else { return false }
        let operation = parsed.operands[1]
        guard parsed.operands[0] != "s3" else {
            let removes = ["rm", "rb"].contains(operation) || (operation == "sync" && parsed.isOn("--delete"))
            return removes && !parsed.isOn("--dryrun")
        }
        let deletes = ["delete-", "batch-delete-", "terminate-"].contains(where: operation.hasPrefix)
        return deletes && !parsed.isOn("--dry-run") && !parsed.isOn("--generate-cli-skeleton")
    }

    /// `gcloud compute instances delete vm`: resource names follow the verb, so only known deletions count.
    private static func gcloudDeletes(_ parsed: ParsedArguments) -> Bool {
        let path = parsed.operands.drop(while: gcloudTracks.contains)
        if path.starts(with: ["storage", "rm"]) { return true }
        return groupDeletes(path, isDeletion: gcloudDeletions.contains) && !parsed.isOn("--dry-run")
    }

    /// `az group delete -n g`: az names resources with options, so the words before its own options are the verb.
    private static func azDeletes(_ arguments: ArraySlice<String>) -> Bool {
        let command = arguments.prefix { word in
            !word.hasPrefix("-") || azGlobalOptions.contains(String(word.prefix { $0 != "=" }))
        }
        let path = ParsedArguments(command, syntax: azSyntax).operands[...]
        if path.first == "rest" { return azRestDeletes(arguments) }
        let parsed = ParsedArguments(arguments, syntax: azSyntax)
        return groupDeletes(path) { $0 == "delete" || $0.hasPrefix("delete-") }
            && !parsed.isOn("--dryrun") && !parsed.isOn("--dry-run")
    }

    /// `az rest --method delete --url …`
    private static func azRestDeletes(_ arguments: ArraySlice<String>) -> Bool {
        let words = arguments.map { $0.lowercased() }
        return words.contains("--method=delete") || zip(words, words.dropFirst()).contains { option, value in
            ["--method", "-m"].contains(option) && value == "delete"
        }
    }

    /// The first word is always a group, also when it reads as a verb: `gcloud run services delete`.
    private static func groupDeletes(_ path: ArraySlice<String>, isDeletion: (String) -> Bool) -> Bool {
        guard let group = path.first, group != "help", group != "find" else { return false }
        return path.dropFirst().first { otherCloudVerbs.contains($0) || isDeletion($0) }.map(isDeletion) ?? false
    }

    private static func gsutilDeletes(_ arguments: ArraySlice<String>) -> Bool {
        guard let verb = arguments.first else { return false }
        if verb == "rm" || verb == "rb" { return true }
        let parsed = ParsedArguments(arguments.dropFirst(), syntax: gsutilRsyncSyntax)
        return verb == "rsync" && parsed.letters.contains("d") && !parsed.letters.contains("n")
    }
}
