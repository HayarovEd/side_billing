package com.kvadroks.billing.side_billing.model.in_dto.client_account


data class UserGroupsDto(
    val usergroups: List<com.kvadroks.billing.side_billing.model.in_dto.client_account.UserGroupDto>,
    val usercnt: Int,
    val fread: Int,
    val fwrite: Int,
    val defaultgroup: Int
)
