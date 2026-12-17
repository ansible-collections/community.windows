Describe -Name 'Test02' {
    It -name 'First Test' {
        { Get-Service } | Should Not Throw
    }
}
