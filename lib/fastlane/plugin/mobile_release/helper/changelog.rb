# frozen_string_literal: true

require "json"

module Fastlane
  module MobileRelease
    # What changed since an app's last release, from the pull requests merged since its tag.
    #
    # Pull requests are grouped by what they deliver: the parent of the issue a pull request closes
    # (a story whose layers landed as a stack), else that issue, else the pull request itself. So a
    # feature landed as five layer PRs is one entry, titled after its story.
    class Changelog
      Entry = Data.define(:type, :title, :prs)
      TYPES = { "feat" => "New", "fix" => "Fixed", "perf" => "Faster" }.freeze
      CONVENTIONAL = /\A(?<type>[a-z]+)(?:\([^)]*\))?!?:\s*(?<subject>.+)\z/

      attr_reader :tag, :entries

      def self.tag_prefix(app) = "#{app}-v"

      def initialize(app:, exclude_types:, source: GitHubSource.new)
        @source = source
        @tag = source.last_tag(self.class.tag_prefix(app))
        prs = source.merged_prs(since: @tag).reject { |pr| excluded?(pr, exclude_types) }
        @entries = group(prs)
      end

      def empty? = entries.empty?

      # Entries a user of the app would notice: new features, fixes, performance.
      def user_visible = entries.select { |e| TYPES.key?(e.type) }

      # Notes for testers: every entry, grouped by type, with the pull request numbers.
      def tester_notes(build_number:, revision:)
        header = "Build #{build_number} · #{revision}"
        return "#{header}\n\nNo changes since #{tag || 'the first release'}." if empty?

        sections = entries.group_by(&:type).map do |type, list|
          lines = list.map { |e| "- #{e.title} (#{e.prs.map { |n| "##{n}" }.join(', ')})" }
          "#{TYPES.fetch(type, type.capitalize)}\n#{lines.join("\n")}"
        end
        "#{header}\n\n#{sections.join("\n\n")}"
      end

      private

      def excluded?(pull, exclude_types)
        pull[:labels].include?("no-release-notes") || exclude_types.include?(type_of(pull[:title]))
      end

      def type_of(title) = title.match(CONVENTIONAL)&.[](:type) || "other"

      def subject_of(title) = title.match(CONVENTIONAL)&.[](:subject) || title

      def group(prs)
        groups = prs.group_by { |pr| group_key(pr) }
        groups.map do |key, members|
          type = members.map { |pr| type_of(pr[:title]) }.min_by { |t| TYPES.keys.index(t) || TYPES.size }
          Entry.new(type: type, title: group_title(key, members), prs: members.map { |pr| pr[:number] }.sort)
        end
      end

      def group_key(pull)
        issue = pull[:closes].first
        return [:pr, pull[:number]] unless issue

        parent = @source.parent(issue)
        parent ? [:issue, parent[:number], parent[:title]] : [:issue, issue[:number], issue[:title]]
      end

      # Story and issue titles often carry an id ("REL-1 · Release core"); the reader needs the name.
      def group_title(key, members)
        title = key.first == :pr ? subject_of(members.first[:title]) : key.last.sub(/\A[A-Z][A-Z0-9]*-\d+\s*·\s*/, "")
        title[0].upcase + title[1..]
      end
    end

    # Git and the GitHub CLI, run in the app's repository.
    class GitHubSource
      def initialize(shell: Shell.new)
        @shell = shell
      end

      def last_tag(prefix)
        out = run(["git", "tag", "--list", "#{prefix}*", "--sort=-creatordate"])
        out.lines.map(&:strip).reject(&:empty?).first
      end

      # [{ number:, title:, labels: [...], closes: [{ number:, title: }] }] merged since the tag and
      # contained in HEAD. Asked of GitHub rather than read from merge commits: a stack merged in one
      # go has a merge commit for its top pull request only, and squash merges have none.
      def merged_prs(since:)
        listed(since).select { |pull| in_head?(pull) && !(since && in_tag?(pull, since)) }
                     .sort_by { |pull| pull["number"] }.map { |pull| summary(pull) }
      end

      private

      def listed(since)
        search = since ? ["--search", "merged:>=#{run(['git', 'log', '-1', '--format=%cI', since]).strip}"] : []
        JSON.parse(run(["gh", "pr", "list", "--state", "merged", "--limit", "500", *search,
                        "--json", "number,title,labels,closingIssuesReferences,headRefOid,mergeCommit"]))
      end

      def summary(pull)
        { number: pull["number"], title: pull["title"], labels: pull["labels"].map { |l| l["name"] },
          closes: pull["closingIssuesReferences"].map { |i| { number: i["number"], title: issue_title(i["number"]) } } }
      end

      def in_head?(pull) = commits_of(pull).any? { |sha| ancestor?(sha, "HEAD") }

      def in_tag?(pull, tag) = commits_of(pull).any? { |sha| ancestor?(sha, tag) }

      def commits_of(pull) = [pull.dig("mergeCommit", "oid"), pull["headRefOid"]].compact

      def ancestor?(sha, ref) = @shell.run(["git", "merge-base", "--is-ancestor", sha, ref]).success?

      public

      def parent(issue)
        # gh fills {owner} and {repo} from the repository it runs in.
        query = "query($owner:String!,$name:String!,$n:Int!){repository(owner:$owner,name:$name)" \
                "{issue(number:$n){parent{number title}}}}"
        data = JSON.parse(run(["gh", "api", "graphql", "-F", "owner={owner}", "-F", "name={repo}",
                               "-F", "n=#{issue[:number]}", "-f", "query=#{query}"]))
        parent = data.dig("data", "repository", "issue", "parent")
        parent && { number: parent["number"], title: parent["title"] }
      end

      private

      def issue_title(number) = run(["gh", "issue", "view", number.to_s, "--json", "title", "--jq", ".title"]).strip

      def run(command)
        result = @shell.run(command)
        raise BuildError, "#{command.first(3).join(' ')} failed:\n#{result.output}" unless result.success?

        result.output
      end
    end
  end
end
