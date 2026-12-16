# Dradis Professional scripting examples

This repo contains scripts you can run in the context of your Dradis Pro appliance. They show how to query the internal database to perform complex operations, gather statistics and more.


# How to use the scripts

1. Clone the repo into your laptop

```
git clone https://github.com/securityroots/dradispro-scripting.git
```

2. Choose one of the scripts or create a new one by modifying it for your needs.
3. SCP it across to your Dradis Pro appliance:

```
$ scp find_xss.rb dradispro@[dradis-ip]:/opt/dradispro/dradispro/current/
```

4. Run the script in the context of the application

```
$ ssh dradispro@[dradis-ip]
$ cd /opt/dradispro/dradispro/current/
$ RAILS_ENV=production bundle exec rails runner find_xss.rb
```

# List of scripts

* `admin_summary`
    * `bi_fields.rb` - Return or update the Custom Project Properties from the BI Dashboard for a specific project
    * `daily_summary.rb` - Finds and outputs all of the Issues added to Dradis in the past 24 hours
    * `find_xss.rb` - Find recent projects with XSS Issues in them
    * `project_association_check.rb` - Checks to make sure all projects are associated with a report template
    * `project_stats.rb` - Find which issues have been found across multiple projects and other project stats
    * `single_project_activity.rb` - Returns all activity (Issues, Evidence, Nodes, Notes, ContentBlocks, Methodology Boards, Methodology Lists, Methodology Cards, Comments, and Tags) for 1 project
    * `top10.rb` - Creates tables of top 10 ports/protocols, services, and OSs in a content block
    * `update_attachment_paths_to_v3.rb` - Updates attachment paths so they match the >= 3.0 format (after one project per tab was introduced)
    * `usage_audit.rb` - Check to see a summary of usage per user over the last month
* `bash_files`
    * `bulk_upload.sh` - Upload multiple tool output files to a project at once, one plugin at a time
    * `migrate_data.sh` - Migrate data from one Dradis instance to another
* `business_intelligence`
    * `extract_projects_bi_data.rb` - Extracts projects' Business Intelligence data
    * `extract_teams_bi_data.rb` - Extracts teams' Business Intelligence data
    * `update_projects_bi_data.rb` - Updates projects' Business Intelligence data
    * `update_teams_bi_data.rb` - Updates teams' Business Intelligence data
    * `year_in_review.rb` - Yearly stats for your Dradis instance
* `erb_files`
    * `delete_nodes_without_evidence.html.erb` - Delete Host Nodes that don't have any Evidence associated with them in a specific project
    * `hide_duplicate_evidence.html.erb` - Set duplicate instances of Evidence to Export|No
    * `issue_id.html.erb` - Adds the unique issue identifier from your Dradis instance to each issue in a project in a new ID field
    * `issue_risk_from_evidence_severity.html.erb` - Set the Issue's `Risk` field value and tag based on the highest `Severity` field value from the associated Evidence
    * `show_first_evidence.html.erb` - Set the first instances of Evidence for each Issue to Show|Yes
    * `tag_issues.html.erb` - Tag Issues based on CVSSv3.BaseScore field
    * `update_evidence.html.erb` - Update each instance of Evidence to contain DataSource, Show, Output and Port
* `issuelibrary`
    * `add_issuelib_entries_to_project.rb` - Add all IssueLibrary entries to a specific project as Issues
    * `export_issuelib.rb` - Exports all your IssueLibrary entries to a single file
    * `issuelib_usage_report.rb` - Lists projects associated with each used IssueLibrary entry
    * `update_issuelib_entries.rb` - Find/replace and add fields to your IssueLibrary entries
* `mappings_and_kits`
    * `convert_kit_to_yaml.rb` - Convert a kit with Ruby (`.rb`) seed files to the YAML kit format required by newer Dradis versions. It runs the kit's `.rb` files, so only convert kits you trust
    * `copy_mappings.rb` - Copy all mappings from one report template to another
    * `export_all_mappings.rb` - Export the Mapping and MappingFields from all report template the kit format
    * `export_kit_config.rb` - Export the mappings and RTPs for kit format
    * `export_mappings_for_kit.rb` - Export the Mappings in a format that can be included in a kit
    * `export_rules_for_kit.rb` - Export the rules in a format that can be included in a Kit or executed to build the ruleset
* `project_create`
    * `bulk_export_projects.rb` - Exports project packages of multiple or all projects that are not in trash, on VM deployments
    * `bulk_export_projects_docker.sh` - Exports project packages of multiple or all projects that are not in trash, on Docker deployments
    * `bulk_import_projects.rb - Imports multiple project packages to new projects on a Dradis instance, designed to work with either of the `bulk_export*` scripts
    * `create_project_apply_projecttemplate.rb` - Create a new Project and apply a Project Template, then return the Project ID.
    * `create_project.rb` - Create a project with a name passed as argument and return the assigned ID
    * `load_project_from_api.rb` - Query a remote JSON API response to get project data and create matching Projects in the Dradis appliance
* `project_update`
    * `cache.rb` - Cache the list of issues for a project; useful for projects with large numbers of issues
    * `create_issue_node_evidence.rb` - Create an Issue, create a Node, and then create an instance of Evidence associated with both
    * `delete_nodes_without_evidence.rb` - Deletes Host Nodes that don't have any Evidence associated with them in a specific project
    * `document_properties.rb` - Return your Document Properties from the Report Content
    * `double_asterisks.rb` - Replaces double asterisks (`**`) from Issues, Evidence, and Content Blocks without removing nested lists
    * `project_methodologies.rb` - Accesses each methodology for a project, then each list, and each card in that list. 
    * `update_attachments_after_node_merge.rb` - Find instances of attachments after merging nodes
    * `update_content_blocks.rb` - Return and edit Content Blocks associated with a specific project
    * `update_issues.rb` - Add a new field to all issues in a specific project
* `remediation_tracker`
    * `export_rt.rb` - Exports all your Remediation Tracker tickets to a single file
    * `send_to_rt.rb` - Sends all Issues in a given project to the Remediation Tracker as Tickets
* `trash`
    * `clear_trash_6_months.rb` - Deletes items >6 months old discarded in trash
    * `empty_trash.rb` - Deletes all projects from the instance-level trash
    * `inactive_projects.rb` - Archives projects inactive for 30+ days. Trashes projects archived for 30+ days. 
    * `recover_trash.rb` - Restores all the items from the Trash feature in a single project


# What does each script do?

Great question:

* Check the script source, there should be a comment near the top with a brief intro.
* Check the [Command Line Interface](http://securityroots.com/dradispro/support/guides/command_line/) guide in the support site.
