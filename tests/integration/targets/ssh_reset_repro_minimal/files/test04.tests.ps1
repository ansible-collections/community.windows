Describe -Name 'Test04' {
    It -name 'First Test' {
        { Get-Service } | Should Not Throw
    }
}
