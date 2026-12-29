--- The presets every player gets, in the folder "Built-in": export strings
--- (as the preset bar's export button makes them), imported like the import
--- button does, so items a game doesn't have leave their layers empty. Made in
--- the game and pasted here; the source files are kept out of the repository.
return {
    -- early-game wall
    "eNqVUttOwzAM/ZXIz+m0MYmH/gAfwCNCU9o4XUSaFMeljGn/jrNLh0QlxEvrpsc+F+cILlFvGGpo8Msj+VQNhBkZNHwgZZ8i1BsN0fQoIDQUDlUnH2oyIQjIYm7JD3wGwtMYFY9EyFk1uPfRKqMyp3jBa+XQqsnzXpm+T6o5KB8zEguTcpR6QTcYeKWee4GrIQXM8pyQFO/xDl4JczAHqaB+OYK3n1BXWw3JuaK9XmvwjL0oYjIxD4m4KoOl7X00wfNBfsVivXgIPmI+2yzVrjPDeYILaRKYJDQZsoIbo0XqKMlb4M6EjCd9Y39YYs/FRoUBWybfVsXPsoQ8mNbHDupHXZpIpjCNqIHQ7iZPeOXT0BFi/Hl0l7C5S9jMEroxVpeV/MEs8blrCWnkq+db5HI4lxoGP+DOIdpZVtnnrpVoCvl61rReTKVciOp6gRYktXts35CaVCSUPjLWjxK5ZNwZxl/hLxr/H8vmzrKdWcoKTq+nb15MEIk=",
    -- mid-game wall
    "eNqdkl1u2zAMx68i8Fku4qbDNh+gbz1BURiyRTtC9VVKrpsVufso10m6wUCBPpmkSf5/JPUOQyCnMjTQ4R+DZEIVCRNmkPCKlEzw0NQSvHLISc7oamRTzMpaTtGYejIxL2lwb/lXPlCYkUSeiDAn0eHBeC2USDn4j0IpBtSiO3Iwmog34gG1mZyIwWISirMpdCEG4nLmE4RRGUo3LGjVkamgeXwHo9+gqe4khGEowM1OgsnoGORczgUvk7ImHznoy6QFOkXVGz9Cc/vjJM999lt93MJVocU+k+mrAvhFz99sO8XSTaYJJRDqdjaEZ38kRL9GBmUTXhFutxDKgrYlrfGYluMUqx1VXJzJa6SRAn/TKiEhTi7+67UX4n39S8Jgw8zNeduzIg1XqPoKtb9ADZ8OXX0c+ou1/GSJ1QTjFw3u5hNSRlpiqymXidsBUZ9XppwLbc8DMUO9u6Dttta1PLJqfZ0bQP0B+2ekLhSCUkeKT8yr4eWPKmP6/yqf5q+/qVJfVfYXlTLa6en0F0EgLgY=",
    -- railway
    "eNq1kkFPwzAMhf9K5HM6McapR34DN4Qqt3VbizQpTrYypv13nNFVO0ziAke/uO99z+oJuiAjJiihpi8m4VBMQpESWDiQRA4eyq0FjyPpkiC7GY/62FJshKd0WYCXOZgk2LxHa4InQ9gMRhetmTkNJnLv0cWNeebeTMFRNOhbI6EOU5AUTU1pJvImDTRu1N3hUcOhfD0Bt59QFo8WQtdlrvLBAicaFxpd/tij43RUwecyWWpZqMlsVegqBTuQUxPt8UNSxQkb9j2UTyqNIaThMmnKjM5VPSbS9CR7skCODjq3UHbaQQXBcVpez/YKuL0LuBS8D7lC7Harz8M9m5r7QimaJNwU+Xy/+eWiI2ruUkGorWY9yXXuRY99o6zx2z848z9c+c3qf+pcmKvMsn5z63n+BnVb9EA=",
    -- What each release brought, by release, oldest first: in the folder "release
    -- showcase" in "Built-in". Players who have "Built-in" already get each release's
    -- once (presets.give_showcase).
    showcase = {
        {
            version = "v0.5.0",
            presets = {
                -- walled double track: Follow the rails, walls right beside the tracks
                "eNq1k01u3DAMha8iaC0Hk7QrHyAXaHdFYNASbRMjiw4ljzsNcvdQHmQ6KGbZ7Khn/nx8oN/swDJDsa3t8Q+hEDeLYMZinT2hZOJk20dnE8yoSRvEiMEEXvuIpgj4oyYGzF5oKXuy/bnx5Ut2hhMaBD+ZDc7ObFRqFGM2QuNUTI+ZgvaZcH4wPybesnnmGHmrkhGgmNs9vBTlAmezpl74iEl14XWctEkK+UExIpyV2La/3iyF37ZtnpzlYajLtAdnqeCseLkoVFMbasnrCpHKWeVUfaiSn9AfUXoGCXudQKA17y6MUFCjIiu+u88pj/emVPb7/QMJ+mpVx0OnPp0wXppkGhPELi/gKY22/a7SzFym/aW7VObuBsFZjHjSt3IOEDNW1nn5F/Bwj6+nsdFqX4R8s3DE+7BXmG+HSgNS/o7C0G26y1UYBTHdSleC/+HQFxr0pWfy4vQXqyfd7ef8CXYL/v4BQWAz+Q==",
                -- four tracks: Follow the rails, evenly spaced with belts between
                "eNrNVEFuwyAQ/ArasxOlTk88oB9ob1VlbezFRsXgAjZ1o/y9i+uoPeTQQ6PmYmAZZmYHiyMo53uMIOFAH5q8dpvBU6AIBUzkg3YW5F0BFntikHKjF9Fj/RoY0FCovR7iAoKn5NYtQVh3IuEsko6dGFD7IJwSBzIx8DcmIitiR/1WPHYuBfHgjHEpl4RHbYJcpitbiMxEE1kzizBgTc2WxQ3O7A/k8xF08w5ysy/AKZWty10BOlLPpjIbg99GNDrOXLC531xqtKc6W6+cqlhpIsMk3GrQrUVTZSVtW5D3XOqdi92yKgtIaEzVYiRWj36kAsjQxOsGpEITuOCxH9bdU3E2WF4yyMo2DM7HTU7nslWjbdYqv2YsPSwMiiPLF8chJfQNA0fbkG+94zGsXr7l7248n9114uEf/Bfp/EU4V8ym/M9s9reZzQu3sTwb1fJknM/85Dx9AjafqmQ=",
            },
        },
    },
}
