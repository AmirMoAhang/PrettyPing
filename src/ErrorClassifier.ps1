#Requires -Version 7.0

function New-PingClassification {
    [CmdletBinding()]
    param(
        [bool]$IsSuccess,
        [string]$ErrorType,
        [string]$ShortLabel,
        [string]$Category,
        [string]$Source,
        [int]$StatusCode,
        [string]$ResponderAddress = '',
        [string]$Diagnostic = ''
    )

    return [PSCustomObject]@{
        IsSuccess        = $IsSuccess
        ErrorType        = $ErrorType
        ShortLabel       = $ShortLabel
        Category         = $Category
        Source           = $Source
        StatusCode       = $StatusCode
        ResponderAddress = $ResponderAddress
        Diagnostic       = $Diagnostic
    }
}

function Resolve-PingReplyClassification {
    <#
    .SYNOPSIS
        Classifies a numeric Windows IP_STATUS / System.Net.NetworkInformation.IPStatus value.
    .DESCRIPTION
        Accepts raw integer status codes to handle Win32 codes absent from the .NET IPStatus enum
        (such as IP_GENERAL_FAILURE = 11050) and to distinguish IPv4/IPv6 aliasing on code 11004.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [int]$StatusCode,

        [string]$ResponderAddress = '',

        [string]$TargetAddress = '',

        [System.Net.Sockets.AddressFamily]$AddressFamily = [System.Net.Sockets.AddressFamily]::InterNetwork
    )

    $cleanResponder = ''
    if (
        -not [string]::IsNullOrWhiteSpace($ResponderAddress) -and
        $ResponderAddress -ne '0.0.0.0' -and
        $ResponderAddress -ne '::' -and
        $ResponderAddress -ne $TargetAddress
    ) {
        $cleanResponder = $ResponderAddress
    }

    $responderNote = if ($cleanResponder) { "; Responder=$cleanResponder" } else { '' }

    switch ($StatusCode) {
        0 {
            return New-PingClassification -IsSuccess $true -ErrorType 'OK' -ShortLabel 'OK' `
                -Category 'Success' -Source 'ICMP' -StatusCode 0 `
                -Diagnostic 'IPStatus=Success(0)'
        }
        11001 {
            return New-PingClassification -IsSuccess $false -ErrorType 'BUFFER TOO SMALL' -ShortLabel 'BUF SMALL' `
                -Category 'NetworkError' -Source 'ICMP' -StatusCode 11001 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=BufferTooSmall(11001)$responderNote"
        }
        11002 {
            return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION NETWORK UNREACHABLE' -ShortLabel 'NET UNREACH' `
                -Category 'Unreachable' -Source 'ICMP' -StatusCode 11002 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=DestinationNetworkUnreachable(11002)$responderNote; ICMP Dest Unreachable (Network)"
        }
        11003 {
            return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION HOST UNREACHABLE' -ShortLabel 'HOST UNREACH' `
                -Category 'Unreachable' -Source 'ICMP' -StatusCode 11003 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=DestinationHostUnreachable(11003)$responderNote; ICMP Dest Unreachable (Host)"
        }
        11004 {
            # In .NET IPStatus, DestinationProtocolUnreachable (IPv4) and DestinationProhibited (IPv6) share value 11004.
            if ($AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
                return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION ADMINISTRATIVELY PROHIBITED' -ShortLabel 'PROHIBITED' `
                    -Category 'Unreachable' -Source 'ICMP' -StatusCode 11004 -ResponderAddress $cleanResponder `
                    -Diagnostic "IPStatus=DestinationProhibited(11004)$responderNote; ICMPv6 Type 1 Code 1"
            }
            return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION PROTOCOL UNREACHABLE' -ShortLabel 'PROTO UNREACH' `
                -Category 'Unreachable' -Source 'ICMP' -StatusCode 11004 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=DestinationProtocolUnreachable(11004)$responderNote; ICMP Type 3 Code 2"
        }
        11005 {
            return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION PORT UNREACHABLE' -ShortLabel 'PORT UNREACH' `
                -Category 'Unreachable' -Source 'ICMP' -StatusCode 11005 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=DestinationPortUnreachable(11005)$responderNote; ICMP Dest Unreachable (Port)"
        }
        11006 {
            return New-PingClassification -IsSuccess $false -ErrorType 'NO RESOURCES' -ShortLabel 'NO RESOURCES' `
                -Category 'NetworkError' -Source 'ICMP' -StatusCode 11006 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=NoResources(11006)$responderNote; Local system lacked network resources"
        }
        11007 {
            return New-PingClassification -IsSuccess $false -ErrorType 'BAD IP OPTION' -ShortLabel 'BAD OPTION' `
                -Category 'IcmpError' -Source 'ICMP' -StatusCode 11007 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=BadOption(11007)$responderNote"
        }
        11008 {
            return New-PingClassification -IsSuccess $false -ErrorType 'HARDWARE ERROR' -ShortLabel 'HW ERROR' `
                -Category 'NetworkError' -Source 'ICMP' -StatusCode 11008 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=HardwareError(11008)$responderNote; Network interface or transmit error"
        }
        11009 {
            return New-PingClassification -IsSuccess $false -ErrorType 'PACKET TOO BIG (FRAGMENTATION NEEDED)' -ShortLabel 'PKT TOO BIG' `
                -Category 'IcmpError' -Source 'ICMP' -StatusCode 11009 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=PacketTooBig(11009)$responderNote; Exceeds path MTU with DF set"
        }
        11010 {
            return New-PingClassification -IsSuccess $false -ErrorType 'REQUEST TIMED OUT' -ShortLabel 'TIMEOUT' `
                -Category 'Timeout' -Source 'ICMP' -StatusCode 11010 `
                -Diagnostic 'IPStatus=TimedOut(11010); No ICMP echo reply before timeout (note: local ARP failure on Windows may also surface as 11010)'
        }
        11011 {
            return New-PingClassification -IsSuccess $false -ErrorType 'BAD REQUEST' -ShortLabel 'BAD REQ' `
                -Category 'NetworkError' -Source 'ICMP' -StatusCode 11011 -ResponderAddress $cleanResponder `
                -Diagnostic "IP_BAD_REQ(11011)$responderNote"
        }
        11012 {
            return New-PingClassification -IsSuccess $false -ErrorType 'BAD ROUTE' -ShortLabel 'BAD ROUTE' `
                -Category 'Unreachable' -Source 'ICMP' -StatusCode 11012 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=BadRoute(11012)$responderNote; Invalid routing path"
        }
        11013 {
            return New-PingClassification -IsSuccess $false -ErrorType 'TTL EXPIRED IN TRANSIT' -ShortLabel 'TTL EXPIRED' `
                -Category 'TtlExpired' -Source 'ICMP' -StatusCode 11013 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=TtlExpired(11013)$responderNote; Hop limit/TTL reached 0 in transit"
        }
        11014 {
            return New-PingClassification -IsSuccess $false -ErrorType 'TTL REASSEMBLY TIME EXCEEDED' -ShortLabel 'REASM TIMEOUT' `
                -Category 'TtlExpired' -Source 'ICMP' -StatusCode 11014 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=TtlReassemblyTimeExceeded(11014)$responderNote; Fragment reassembly timed out"
        }
        11015 {
            return New-PingClassification -IsSuccess $false -ErrorType 'PARAMETER PROBLEM' -ShortLabel 'PARAM PROBLEM' `
                -Category 'IcmpError' -Source 'ICMP' -StatusCode 11015 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=ParameterProblem(11015)$responderNote; Malformed IP header reported by node"
        }
        11016 {
            return New-PingClassification -IsSuccess $false -ErrorType 'SOURCE QUENCH' -ShortLabel 'SRC QUENCH' `
                -Category 'IcmpError' -Source 'ICMP' -StatusCode 11016 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=SourceQuench(11016)$responderNote; Remote node signaled congestion"
        }
        11017 {
            return New-PingClassification -IsSuccess $false -ErrorType 'OPTION TOO BIG' -ShortLabel 'OPT TOO BIG' `
                -Category 'IcmpError' -Source 'ICMP' -StatusCode 11017 -ResponderAddress $cleanResponder `
                -Diagnostic "IP_OPTION_TOO_BIG(11017)$responderNote"
        }
        11018 {
            return New-PingClassification -IsSuccess $false -ErrorType 'BAD DESTINATION' -ShortLabel 'BAD DEST' `
                -Category 'Unreachable' -Source 'ICMP' -StatusCode 11018 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=BadDestination(11018)$responderNote; Destination IP address is invalid"
        }
        11032 {
            return New-PingClassification -IsSuccess $false -ErrorType 'NEGOTIATING IPSEC' -ShortLabel 'IPSEC WAIT' `
                -Category 'NetworkError' -Source 'ICMP' -StatusCode 11032 -ResponderAddress $cleanResponder `
                -Diagnostic "IP_NEGOTIATING_IPSEC_POLICY(11032)$responderNote"
        }
        11040 {
            return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION UNREACHABLE' -ShortLabel 'UNREACHABLE' `
                -Category 'Unreachable' -Source 'ICMP' -StatusCode 11040 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=DestinationUnreachable(11040)$responderNote; Generic ICMP Destination Unreachable"
        }
        11041 {
            return New-PingClassification -IsSuccess $false -ErrorType 'TIME EXCEEDED' -ShortLabel 'TIME EXCEED' `
                -Category 'TtlExpired' -Source 'ICMP' -StatusCode 11041 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=TimeExceeded(11041)$responderNote"
        }
        11042 {
            return New-PingClassification -IsSuccess $false -ErrorType 'BAD HEADER' -ShortLabel 'BAD HEADER' `
                -Category 'IcmpError' -Source 'ICMP' -StatusCode 11042 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=BadHeader(11042)$responderNote"
        }
        11043 {
            return New-PingClassification -IsSuccess $false -ErrorType 'UNRECOGNIZED NEXT HEADER' -ShortLabel 'BAD NEXT HDR' `
                -Category 'IcmpError' -Source 'ICMP' -StatusCode 11043 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=UnrecognizedNextHeader(11043)$responderNote"
        }
        11044 {
            return New-PingClassification -IsSuccess $false -ErrorType 'ICMP ERROR' -ShortLabel 'ICMP ERROR' `
                -Category 'IcmpError' -Source 'ICMP' -StatusCode 11044 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=IcmpError(11044)$responderNote"
        }
        11045 {
            return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION SCOPE MISMATCH' -ShortLabel 'SCOPE ERR' `
                -Category 'Unreachable' -Source 'ICMP' -StatusCode 11045 -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=DestinationScopeMismatch(11045)$responderNote; Source and destination address scopes do not match"
        }
        11050 {
            return New-PingClassification -IsSuccess $false -ErrorType 'GENERAL FAILURE' -ShortLabel 'GEN FAILURE' `
                -Category 'NetworkError' -Source 'ICMP' -StatusCode 11050 -ResponderAddress $cleanResponder `
                -Diagnostic "IP_GENERAL_FAILURE(11050)$responderNote; Interface down, missing route, or firewall/WFP block"
        }
        default {
            $enumName = [System.Enum]::GetName([System.Net.NetworkInformation.IPStatus], $StatusCode)
            $label = if ($enumName) { $enumName } else { 'Unknown' }
            return New-PingClassification -IsSuccess $false -ErrorType "ICMP ERROR ($($label.ToUpperInvariant()))" -ShortLabel 'UNKNOWN ERR' `
                -Category 'NetworkError' -Source 'ICMP' -StatusCode $StatusCode -ResponderAddress $cleanResponder `
                -Diagnostic "IPStatus=$label($StatusCode)$responderNote"
        }
    }
}

function Resolve-PingExceptionClassification {
    <#
    .SYNOPSIS
        Unwraps AggregateException / PingException to classify SocketException, Win32Exception, and DNS failures.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Exception]$Exception,

        [ValidateSet('Ping', 'DNS')]
        [string]$Phase = 'Ping'
    )

    # Flatten nested wrapper exceptions to find SocketException or Win32Exception
    $current = $Exception
    $socketEx = $null
    $win32Ex = $null
    $visited = [System.Collections.Generic.HashSet[System.Exception]]::new()

    while ($null -ne $current -and $visited.Add($current)) {
        if ($current -is [System.Net.Sockets.SocketException] -and $null -eq $socketEx) {
            $socketEx = $current
        }
        if ($current -is [System.ComponentModel.Win32Exception] -and $null -eq $win32Ex) {
            $win32Ex = $current
        }
        if ($current -is [System.AggregateException] -and $current.InnerExceptions.Count -gt 0) {
            $current = $current.InnerExceptions[0]
        }
        else {
            $current = $current.InnerException
        }
    }

    $baseMessage = ($Exception.GetBaseException().Message -replace '\r?\n', ' ').Trim()

    if ($null -ne $socketEx) {
        $code = [int]$socketEx.SocketErrorCode
        $msg = ($socketEx.Message -replace '\r?\n', ' ').Trim()

        # DNS phase or Winsock DNS codes (11001-11004)
        switch ($code) {
            11001 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DNS RESOLUTION FAILURE' -ShortLabel 'DNS FAIL' `
                    -Category 'DnsFailure' -Source 'DNS' -StatusCode $code `
                    -Diagnostic "SocketError=HostNotFound(11001); $msg"
            }
            11002 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DNS RESOLUTION FAILURE (TEMPORARY)' -ShortLabel 'DNS TEMP' `
                    -Category 'DnsFailure' -Source 'DNS' -StatusCode $code `
                    -Diagnostic "SocketError=TryAgain(11002); $msg"
            }
            11003 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DNS RESOLUTION FAILURE (NON-RECOVERABLE)' -ShortLabel 'DNS ERROR' `
                    -Category 'DnsFailure' -Source 'DNS' -StatusCode $code `
                    -Diagnostic "SocketError=NoRecovery(11003); $msg"
            }
            11004 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DNS RESOLUTION FAILURE (NO DATA)' -ShortLabel 'DNS NO DATA' `
                    -Category 'DnsFailure' -Source 'DNS' -StatusCode $code `
                    -Diagnostic "SocketError=NoData(11004); $msg"
            }
            10051 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION NETWORK UNREACHABLE' -ShortLabel 'NET UNREACH' `
                    -Category 'Unreachable' -Source 'Socket' -StatusCode $code `
                    -Diagnostic "SocketError=NetworkUnreachable(10051/WSAENETUNREACH); $msg"
            }
            10065 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION HOST UNREACHABLE' -ShortLabel 'HOST UNREACH' `
                    -Category 'Unreachable' -Source 'Socket' -StatusCode $code `
                    -Diagnostic "SocketError=HostUnreachable(10065/WSAEHOSTUNREACH); $msg"
            }
            10050 {
                return New-PingClassification -IsSuccess $false -ErrorType 'NETWORK DOWN' -ShortLabel 'NET DOWN' `
                    -Category 'NetworkError' -Source 'Socket' -StatusCode $code `
                    -Diagnostic "SocketError=NetworkDown(10050/WSAENETDOWN); Local network subsystem unreachable; $msg"
            }
            10060 {
                return New-PingClassification -IsSuccess $false -ErrorType 'REQUEST TIMED OUT' -ShortLabel 'TIMEOUT' `
                    -Category 'Timeout' -Source 'Socket' -StatusCode $code `
                    -Diagnostic "SocketError=TimedOut(10060/WSAETIMEDOUT); $msg"
            }
            10013 {
                return New-PingClassification -IsSuccess $false -ErrorType 'ACCESS DENIED (FIREWALL/POLICY)' -ShortLabel 'ACCESS DENY' `
                    -Category 'NetworkError' -Source 'Socket' -StatusCode $code `
                    -Diagnostic "SocketError=AccessDenied(10013/WSAEACCES); $msg"
            }
            10049 {
                return New-PingClassification -IsSuccess $false -ErrorType 'ADDRESS NOT AVAILABLE' -ShortLabel 'NO ADDR' `
                    -Category 'NetworkError' -Source 'Socket' -StatusCode $code `
                    -Diagnostic "SocketError=AddressNotAvailable(10049/WSAEADDRNOTAVAIL); $msg"
            }
            10022 {
                return New-PingClassification -IsSuccess $false -ErrorType 'INVALID ARGUMENT' -ShortLabel 'BAD ARG' `
                    -Category 'NetworkError' -Source 'Socket' -StatusCode $code `
                    -Diagnostic "SocketError=InvalidArgument(10022/WSAEINVAL); $msg"
            }
            default {
                $cat = if ($Phase -eq 'DNS') { 'DnsFailure' } else { 'NetworkError' }
                $type = if ($Phase -eq 'DNS') { 'DNS RESOLUTION FAILURE' } else { 'GENERAL FAILURE' }
                $short = if ($Phase -eq 'DNS') { 'DNS FAIL' } else { 'GEN FAILURE' }
                return New-PingClassification -IsSuccess $false -ErrorType $type -ShortLabel $short `
                    -Category $cat -Source $(if ($Phase -eq 'DNS') { 'DNS' } else { 'Socket' }) -StatusCode $code `
                    -Diagnostic "SocketError=$($socketEx.SocketErrorCode)($code); $msg"
            }
        }
    }

    if ($null -ne $win32Ex) {
        $nativeCode = [int]$win32Ex.NativeErrorCode
        $msg = ($win32Ex.Message -replace '\r?\n', ' ').Trim()

        switch ($nativeCode) {
            1231 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION NETWORK UNREACHABLE' -ShortLabel 'NET UNREACH' `
                    -Category 'Unreachable' -Source 'Win32' -StatusCode $nativeCode `
                    -Diagnostic "Win32Error=ERROR_NETWORK_UNREACHABLE(1231); $msg"
            }
            1232 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION HOST UNREACHABLE' -ShortLabel 'HOST UNREACH' `
                    -Category 'Unreachable' -Source 'Win32' -StatusCode $nativeCode `
                    -Diagnostic "Win32Error=ERROR_HOST_UNREACHABLE(1232); $msg"
            }
            1234 {
                return New-PingClassification -IsSuccess $false -ErrorType 'DESTINATION PORT UNREACHABLE' -ShortLabel 'PORT UNREACH' `
                    -Category 'Unreachable' -Source 'Win32' -StatusCode $nativeCode `
                    -Diagnostic "Win32Error=ERROR_PORT_UNREACHABLE(1234); $msg"
            }
            5 {
                return New-PingClassification -IsSuccess $false -ErrorType 'ACCESS DENIED (FIREWALL/POLICY)' -ShortLabel 'ACCESS DENY' `
                    -Category 'NetworkError' -Source 'Win32' -StatusCode $nativeCode `
                    -Diagnostic "Win32Error=ERROR_ACCESS_DENIED(5); $msg"
            }
            11050 {
                return New-PingClassification -IsSuccess $false -ErrorType 'GENERAL FAILURE' -ShortLabel 'GEN FAILURE' `
                    -Category 'NetworkError' -Source 'Win32' -StatusCode $nativeCode `
                    -Diagnostic "Win32Error=IP_GENERAL_FAILURE(11050); $msg"
            }
            default {
                if ($nativeCode -ge 11002 -and $nativeCode -le 11045 -and $Phase -eq 'Ping') {
                    return Resolve-PingReplyClassification -StatusCode $nativeCode
                }
                return New-PingClassification -IsSuccess $false -ErrorType 'GENERAL FAILURE' -ShortLabel 'GEN FAILURE' `
                    -Category 'NetworkError' -Source 'Win32' -StatusCode $nativeCode `
                    -Diagnostic "Win32Error=$nativeCode; $msg"
            }
        }
    }

    if ($Phase -eq 'DNS') {
        return New-PingClassification -IsSuccess $false -ErrorType 'DNS RESOLUTION FAILURE' -ShortLabel 'DNS FAIL' `
            -Category 'DnsFailure' -Source 'DNS' -StatusCode -1 `
            -Diagnostic "$($Exception.GetType().Name): $baseMessage"
    }

    return New-PingClassification -IsSuccess $false -ErrorType 'GENERAL FAILURE' -ShortLabel 'GEN FAILURE' `
        -Category 'NetworkError' -Source 'Ping' -StatusCode -1 `
        -Diagnostic "$($Exception.GetType().Name): $baseMessage"
}
