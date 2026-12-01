@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Console tools by design: colored status lines, interactive pickers and the dry run
        # listing are for the person running the script, not for the pipeline.
        'PSAvoidUsingWriteHost'
    )
    # Every other suppression is scoped in the script with a SuppressMessageAttribute and a
    # justification, so the rule stays active for new code.
}
