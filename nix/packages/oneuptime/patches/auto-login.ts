/*
 * The app listens on every interface, so the connection itself has to come from
 * this machine: a browser here, or the ingress, which only listens on loopback.
 */
router.post(
  "/auto-login",
  async (
    req: ExpressRequest,
    res: ExpressResponse,
    next: NextFunction,
  ): Promise<void> => {
    try {
      const email: string | undefined =
        process.env["ONEUPTIME_AUTO_LOGIN_EMAIL"];

      if (
        !email ||
        !["127.0.0.1", "::1", "::ffff:127.0.0.1"].includes(
          req.socket.remoteAddress || "",
        )
      ) {
        throw new BadDataException("Automatic sign-in is off.");
      }

      const user: User | null = await UserService.findOneBy({
        query: { email: new Email(email) },
        select: {
          _id: true,
          name: true,
          email: true,
          isMasterAdmin: true,
          isBlocked: true,
          profilePictureId: true,
          timezone: true,
          clockFormat: true,
        },
        props: { isRoot: true },
      });

      if (!user?.id || user.isBlocked) {
        throw new BadDataException("The automatic sign-in account is missing.");
      }

      await AccessTokenService.refreshUserAllPermissions(user.id);
      await finalizeUserLogin({
        req,
        res,
        user,
        isGlobalLogin: true,
        signIn: { method: SignInMethod.Password },
      });

      // The session is in the cookies alone, so another site cannot read it.
      return Response.sendEntityResponse(
        req,
        res,
        UserResponse.toResponseUser(user),
        User,
      );
    } catch (err) {
      return next(err);
    }
  },
);

export default router;
